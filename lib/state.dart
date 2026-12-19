import 'dart:async';

import 'package:flutter/foundation.dart';

import 'alerts.dart';
import 'api.dart';
import 'cache.dart';
import 'l10n/app_localizations_ru.dart';
import 'room.dart';
import 'vault.dart';
export 'room.dart';
part 'outbox.dart';

class ChatState extends ChangeNotifier {
  final Api api;
  final Vault vault;
  final Cache cache;
  final Alerts alerts;
  ChatState(this.api, this.vault, this.cache, {this.alerts = const Alerts()});

  void _changed() => notifyListeners();
  int _epoch = 0, _cursor = 0, routeVersion = 0;
  String? _token;
  String user = '';
  String get account => '${vault.key}:$user';
  bool get authorized => _token != null;
  bool busy = false, loading = false, storageError = false, active = true;
  bool enabled = false, denied = false, notificationError = false;
  bool _checking = false;
  String? _alertRoom;
  Failure? loginError, error;
  List<String> names = [];
  final rooms = <String, Room>{};
  Room? current;
  final pictures = <String, Future<Uint8List>>{};
  final _failedImages = <String>{};
  final _destinations = <String, String>{};
  Future<void> _writes = Future.value();
  Future<void> get saved => _writes;
  Room room(String name) => rooms.putIfAbsent(name, () => Room(name));

  // Preserve the order of writes even when a login or logout intervenes.
  Future<bool> _write(Future<void> Function() action) {
    final epoch = _epoch;
    final result = _writes.then((_) async {
      try {
        await action();
        return true;
      } catch (_) {
        if (epoch == _epoch) {
          storageError = true;
          notifyListeners();
        }
        return false;
      }
    });
    _writes = result.then((_) {});
    return result;
  }

  Future<bool> _persist([Room? r]) {
    final owner = account;
    final value = r?.snapshot() ?? {'names': names, 'enabled': enabled};
    return _write(
      () => cache.put(owner, r == null ? 'meta' : 'room:${r.name}', value),
    );
  }

  Future<void> save() async {
    if (!authorized) return;
    storageError = false;
    await Future.wait([_persist(), for (final r in rooms.values) _persist(r)]);
    notifyListeners();
  }

  Future<void> restore() async {
    try {
      final data = await vault.read();
      if (data != null) await _start(data['user'], data['token']);
    } catch (_) {
      loginError = Failure.storage;
    }
  }

  Future<void> login(String name, String password) async {
    if (busy || authorized || name.trim().isEmpty || password.isEmpty) return;
    busy = true;
    loginError = null;
    notifyListeners();
    try {
      final token = await api.login(name.trim(), password);
      await _writes;
      await vault.write({'user': name.trim(), 'token': token});
      await _start(name.trim(), token);
    } on Failure catch (e) {
      loginError = e;
    } catch (_) {
      loginError = Failure.storage;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _start(String name, String token) async {
    final data = await cache.read('${vault.key}:$name');
    final restored = {
      for (final e in data.entries)
        if (e.key.startsWith('room:'))
          e.key.substring(5): Room.restore(e.key.substring(5), e.value),
    };
    names = List<String>.from(data['meta']?['names'] ?? []);
    enabled = data['meta']?['enabled'] ?? false;
    _epoch++;
    user = name;
    _token = token;
    rooms.addAll(restored);
    final target = _destinations.remove(account);
    if (target != null) {
      current = room(target);
      _alertRoom = target;
      markRead(current!);
    }
    if (current != null) _thumbnails(current!);
    notifyListeners();
    unawaited(check());
  }

  void openFromAlert(String owner, String name) {
    if (authorized && owner == account) {
      _alertRoom = name;
      routeVersion++;
      select(name);
    } else {
      _destinations[owner] = name;
    }
  }

  Future<void> logout({bool expired = false}) async {
    final token = _token, owner = account;
    if (token == null) return;
    if (expired && _alertRoom != null) _destinations[owner] = _alertRoom!;
    _alertRoom = null;
    _epoch++;
    _token = null;
    user = '';
    current = null;
    names = [];
    pictures.clear();
    _failedImages.clear();
    rooms.clear();
    _checking = false;
    loading = false;
    error = null;
    enabled = false;
    denied = false;
    notificationError = false;
    loginError = expired ? Failure.expired : null;
    final clearSession = vault.write(null);
    if (!expired) {
      _destinations.remove(owner);
      unawaited(api.logout(token).catchError((Object _) {}));
      unawaited(_write(() => cache.clear(owner)));
      unawaited(alerts.clear(owner).catchError((Object _) {}));
    }
    notifyListeners();
    try {
      await clearSession;
      await _writes;
    } catch (_) {
      loginError = Failure.storage;
      notifyListeners();
    }
  }

  Future<void> toggleAlerts() async {
    final epoch = _epoch;
    final requested = !enabled;
    bool ok = false;
    try {
      ok = requested && await alerts.permission();
    } catch (_) {
      ok = false;
    }
    if (epoch != _epoch) return;
    enabled = ok;
    denied = requested && !ok;
    notificationError = false;
    await _persist();
    notifyListeners();
  }

  void mute(Room r) {
    r.muted = !r.muted;
    unawaited(_persist(r));
    notifyListeners();
  }

  void setActive(bool value) {
    if (active == value) return;
    active = value;
    if (active) unawaited(check());
  }

  Future<void> refresh() async {
    if (loading || !authorized) return;
    final epoch = _epoch;
    loading = true;
    notifyListeners();
    try {
      final result = await api.channels(_token!);
      if (epoch != _epoch) return;
      names = result;
      error = null;
      await _persist();
    } on Failure catch (e) {
      if (epoch != _epoch) return;
      if (e == Failure.expired) {
        await logout(expired: true);
        return;
      }
      error = e;
    } finally {
      if (epoch == _epoch) {
        loading = false;
        notifyListeners();
      }
    }
  }

  /// Bound server load on installations with hundreds of public channels.
  Future<void> check() async {
    if (!active || !authorized || _checking) return;
    final epoch = _epoch;
    _checking = true;
    try {
      await refresh();
      if (epoch != _epoch || !active) return;
      if (error != null) {
        if (current != null) {
          current!.error = error;
          notifyListeners();
        }
        return;
      }
      for (final r in rooms.values.toList()) {
        if (r.queue.isNotEmpty) unawaited(_drain(r, verified: true));
      }
      final focus = current;
      if (focus != null) await load(focus);
      if (epoch != _epoch || !active || names.isEmpty) return;
      final batch = {
        ...rooms.values.where((r) => r.initialized).take(6).map((r) => r.name),
        for (int i = 0; i < 10; i++) names[(_cursor + i) % names.length],
      }..remove(focus?.name);
      _cursor = (_cursor + 10) % names.length;
      final todo = batch.iterator;
      Future<void> worker() async {
        while (epoch == _epoch && active && todo.moveNext()) {
          final r = room(todo.current);
          if (r != current) await load(r, probe: true);
        }
      }

      await Future.wait([worker(), worker(), worker()]);
    } finally {
      if (epoch == _epoch) _checking = false;
    }
  }

  void select(String? name) {
    if (!authorized) return;
    if (name != _alertRoom) _alertRoom = null;
    if (current?.name != name) {
      pictures.clear();
      _failedImages.clear();
    }
    current = name == null ? null : room(name);
    final r = current;
    if (r != null) {
      _thumbnails(r);
      if (r.offset <= 1) markRead(r);
      if (!r.loading) unawaited(load(r));
    }
    notifyListeners();
  }

  void markRead(Room r) {
    if (current != r || !active) return;
    if (r.unread == 0 && r.anchor == null) return;
    r.anchor = null;
    r.unread = 0;
    unawaited(_persist(r));
    notifyListeners();
  }

  Future<void> load(Room r, {bool older = false, bool probe = false}) async {
    if (!authorized || r.loading || rooms[r.name] != r) return;
    final epoch = _epoch, token = _token!;
    r.loading = true;
    if (!probe) notifyListeners();
    try {
      final previous = r.latest;
      final baseline = probe && !r.initialized;
      final page = await api.page(
        token,
        r.name,
        older ? r.before : 2147483647,
        limit: baseline ? 1 : 20,
      );
      if (epoch != _epoch) return;
      // A one-message probe only establishes the baseline. Fetch a real page
      // before advancing the cursor if this channel has changed.
      if (baseline &&
          (current == r ||
              (previous != null &&
                  page.isNotEmpty &&
                  page.first.id > previous))) {
        r.loading = false;
        await load(r);
        return;
      }
      // Bridge gaps after a long offline interval using strictly decreasing IDs.
      final fetched = {for (final msg in page) msg.id: msg};
      if (!older && previous != null && previous > 0 && page.length == 20) {
        var cursor = fetched.keys.reduce((a, b) => a < b ? a : b);
        while (cursor > previous && active) {
          final extra = await api.page(token, r.name, cursor);
          if (epoch != _epoch) return;
          if (extra.isEmpty) break;
          for (final m in extra) {
            fetched[m.id] = m;
          }
          final next = fetched.keys.reduce((a, b) => a < b ? a : b);
          if (next >= cursor || extra.length < 20) break;
          cursor = next;
        }
      }
      final incoming = fetched.values
          .where(
            (m) =>
                !older &&
                previous != null &&
                m.id > previous &&
                m.author != user,
          )
          .length;
      final opened = r == current;
      if (!older) {
        r.latest = fetched.keys.fold<int>(
          previous ?? 0,
          (a, b) => a > b ? a : b,
        );
        if (opened && active && r.offset <= 1) {
          r.unread = 0;
          r.anchor = null;
        } else {
          r.unread += incoming;
        }
      }
      // A one-ID baseline is metadata only, not a loaded conversation.
      if (!baseline) {
        if (older || !r.initialized || r.messages.isEmpty) {
          r.more = page.length == 20;
        }
        if (r.offset > 1 && incoming > 0 && r.messages.isNotEmpty) {
          r.anchor ??= r.history.first.id;
        }
        r.messages.addAll(fetched);
        r.initialized = true;
        if (!opened && r.messages.length > Room.limit) {
          for (final m in r.history.skip(Room.limit)) {
            r.messages.remove(m.id);
          }
          r.more = true;
        }
        if (opened) _thumbnails(r);
      }
      r.error = null;
      if (baseline && previous == r.latest) return;
      final persisted = await _persist(r);
      if (persisted &&
          epoch == _epoch &&
          incoming > 0 &&
          active &&
          enabled &&
          !r.muted &&
          current != r) {
        try {
          final ok = await alerts.show(
            account,
            r.name,
            AppLocalizationsRu().inbound(incoming),
          );
          if (epoch == _epoch) notificationError = !ok;
        } catch (_) {
          if (epoch == _epoch) notificationError = true;
        }
      }
    } on Failure catch (e) {
      if (epoch != _epoch) return;
      if (e == Failure.expired) {
        await logout(expired: true);
        return;
      }
      r.error = e;
      r.olderFailed = older;
    } finally {
      if (epoch == _epoch) {
        r.loading = false;
        notifyListeners();
      }
    }
  }

  void _thumbnails(Room r) {
    for (final msg in r.messages.values) {
      if (msg.link != null) {
        fetch(
          msg.link!,
          false,
          retry: _failedImages.contains('false:${msg.link}'),
        );
      }
    }
  }

  void fetch(String link, bool full, {bool retry = false}) {
    final key = '$full:$link';
    if (!authorized || (!retry && pictures.containsKey(key))) return;
    final epoch = _epoch, owner = account, token = _token!;
    _failedImages.remove(key);
    Future<Uint8List> retrieve() async {
      final saved = await cache.image(owner, key);
      if (saved != null) return saved;
      if (epoch != _epoch) throw Failure.expired;
      final bytes = await api.picture(token, link, full);
      if (epoch == _epoch) {
        await _write(() => cache.storeImage(owner, key, bytes));
      }
      return bytes;
    }

    final future = retrieve();
    pictures[key] = future;
    future.then<void>(
      (_) {},
      onError: (Object e) {
        if (epoch != _epoch) return;
        _failedImages.add(key);
        if (e == Failure.expired) unawaited(logout(expired: true));
      },
    );
    if (retry) notifyListeners();
  }
}
