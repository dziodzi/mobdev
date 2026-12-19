import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'vault.dart';

class Room {
  final String name;
  Room(this.name);
  String draft = '';
  String? pending;
  int revision = 0;
  int? pendingRevision;
  bool sending = false,
      loading = false,
      more = true,
      initialized = false,
      olderFailed = false;
  Failure? error, sendError;
  final messages = <int, Message>{};
  int before = 2147483647;
  double offset = 0;
  List<Message> get history =>
      messages.values.toList()..sort((a, b) => b.id.compareTo(a.id));
}

class ChatState extends ChangeNotifier {
  final Api api;
  final Vault vault;
  ChatState(this.api, this.vault);
  int _epoch = 0;
  String? _token;
  String user = '';
  bool get authorized => _token != null;
  bool busy = false, loading = false;
  Failure? loginError, error;
  bool storageError = false;
  List<String> names = [];
  final rooms = <String, Room>{};
  Room? current;
  final pictures = <String, Future<Uint8List>>{};

  Future<void> restore() async {
    try {
      final data = await vault.read();
      if (data == null) return;
      user = data['user'];
      for (final entry in (data['rooms'] as Map).entries) {
        final room = Room(entry.key)
          ..draft = entry.value['draft']
          ..pending = entry.value['pending'];
        if (entry.value['same'] == true) room.pendingRevision = 0;
        rooms[room.name] = room;
      }
      _token = data['token'];
      if (authorized) unawaited(refresh());
    } catch (_) {
      loginError = Failure.storage;
    }
  }

  Future<void> save() async {
    final epoch = _epoch;
    try {
      await vault.write(
        user.isEmpty
            ? null
            : {
                'user': user,
                'token': _token,
                'rooms': {
                  for (final r in rooms.values)
                    if (r.draft.isNotEmpty || r.pending != null)
                      r.name: {
                        'draft': r.draft,
                        'pending': r.pending,
                        'same': r.revision == r.pendingRevision,
                      },
                },
              },
      );
      if (epoch == _epoch && storageError) {
        storageError = false;
        notifyListeners();
      }
    } catch (_) {
      if (epoch == _epoch) {
        storageError = true;
        notifyListeners();
      }
    }
  }

  Future<void> login(String name, String password) async {
    if (busy || authorized || name.trim().isEmpty || password.isEmpty) return;
    busy = true;
    loginError = null;
    notifyListeners();
    try {
      _token = await api.login(name.trim(), password);
      _epoch++;
      if (user != name.trim()) rooms.clear();
      user = name.trim();
      unawaited(save());
      unawaited(refresh());
    } on Failure catch (e) {
      loginError = e;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void logout({bool expired = false}) {
    final token = _token;
    if (token == null) return;
    _epoch++;
    _token = null;
    current = null;
    names = [];
    pictures.clear();
    loading = false;
    error = null;
    loginError = expired ? Failure.expired : null;
    if (!expired) {
      user = '';
      rooms.clear();
      unawaited(api.logout(token).catchError((Object _) {}));
    } else {
      // Keep unsent work for reauthentication by the same account only.
      for (final room in rooms.values) {
        room.messages.clear();
        room.initialized = false;
        room.sending = false;
        room.loading = false;
        room.before = 2147483647;
        room.offset = 0;
      }
    }
    unawaited(save());
    notifyListeners();
  }

  Future<void> _run(
    Future<void> Function(String) action,
    void Function(Failure) fail,
    void Function() done,
  ) async {
    final epoch = _epoch;
    notifyListeners();
    try {
      await action(_token!);
    } on Failure catch (e) {
      if (epoch != _epoch) return;
      if (e == Failure.expired) {
        logout(expired: true);
        return;
      }
      fail(e);
    } finally {
      if (epoch == _epoch) {
        done();
        notifyListeners();
      }
    }
  }

  Future<void> refresh() async {
    if (loading || !authorized) return;
    loading = true;
    error = null;
    final epoch = _epoch;
    await _run(
      (token) async {
        final result = await api.channels(token);
        if (epoch == _epoch) names = result;
      },
      (e) => error = e,
      () => loading = false,
    );
  }

  void select(String? name) {
    current = name == null ? null : rooms.putIfAbsent(name, () => Room(name));
    notifyListeners();
    if (current != null && !current!.initialized) unawaited(load(current!));
  }

  Future<void> load(Room room, {bool older = false}) async {
    if (room.loading || !authorized) return;
    final epoch = _epoch;
    room.loading = true;
    room.error = null;
    await _run(
      (token) async {
        final page = await api.page(
          token,
          room.name,
          older ? room.before : 2147483647,
        );
        if (epoch != _epoch) return;
        if (older || !room.initialized || room.messages.isEmpty) {
          room.more = page.length == 20;
        }
        for (final m in page) {
          room.messages[m.id] = m;
          if (m.id < room.before) room.before = m.id;
          if (m.link != null) fetch(m.link!, false);
        }
        room.initialized = true;
      },
      (e) {
        room.error = e;
        room.olderFailed = older;
      },
      () => room.loading = false,
    );
  }

  void fetch(String link, bool full, {bool retry = false}) {
    final key = '$full:$link';
    if (!retry && pictures.containsKey(key)) return;
    final epoch = _epoch;
    final future = api.picture(_token!, link, full);
    pictures[key] = future;
    future.then<void>(
      (_) {},
      onError: (Object e) {
        if (e == Failure.expired && epoch == _epoch) logout(expired: true);
      },
    );
    if (retry) notifyListeners();
  }

  void edit(Room r, String text) {
    r.draft = text;
    r.revision++;
    unawaited(save());
    notifyListeners();
  }

  void recover(Room r) {
    final text = r.pending!;
    r.pending = null;
    edit(r, r.draft.isEmpty || r.draft == text ? text : '$text\n${r.draft}');
  }

  Future<void> send(Room r, {bool retry = false}) async {
    if (!authorized || r.sending || retry != (r.pending != null)) return;
    final text = r.pending ?? r.draft;
    if (text.trim().isEmpty) return;
    if (!retry) r.pendingRevision = r.revision;
    r.pending = text;
    r.sending = true;
    r.sendError = null;
    final epoch = _epoch;
    unawaited(save());
    await _run(
      (token) async {
        final id = await api.send(token, user, r.name, text);
        if (epoch != _epoch) return;
        r.messages[id] = Message(id, user, text);
        if (r.revision == r.pendingRevision) r.draft = '';
        r.pending = null;
        unawaited(save());
      },
      (e) => r.sendError = e,
      () => r.sending = false,
    );
  }
}
