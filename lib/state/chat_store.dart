import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/chat_api.dart';
import '../data/local_store.dart';
import '../data/models.dart';

class ChannelState {
  List<ChatMessage> messages = [];
  List<OutgoingMessage> outgoing = [];
  bool loading = false;
  bool loadingOlder = false;
  bool hasMore = true;
  bool loaded = false;
  bool sending = false;
  FailureKind? error;
  FailureKind? olderError;
  double scrollOffset = 0;
}

class ChatStore extends ChangeNotifier {
  final ChatApi api;
  final LocalStore local;
  ChatStore(this.api, this.local);

  bool booting = true;
  bool loginBusy = false;
  FailureKind? loginError;
  bool sessionExpired = false;
  String? username;
  String? token;
  String? selectedChannel;
  List<String> channels = [];
  bool channelsLoading = false;
  FailureKind? channelsError;
  final Map<String, ChannelState> chats = {};
  Map<String, String> drafts = {};
  int _epoch = 0;
  int _outgoingSequence = 0;
  Future<void> _draftWrites = Future.value();
  Future<void> _outboxWrites = Future.value();

  bool get loggedIn => username != null && token != null;
  ChannelState stateFor(String channel) =>
      chats.putIfAbsent(channel, ChannelState.new);
  bool _active(int epoch) => epoch == _epoch && loggedIn;

  Future<void> bootstrap() async {
    try {
      final session = await local.readSession();
      if (session != null) {
        username = session.$1;
        token = session.$2;
        drafts = await local.readDrafts(session.$1);
        final savedOutbox = await local.readOutbox(session.$1);
        for (final entry in savedOutbox.entries) {
          stateFor(entry.key).outgoing = entry.value;
        }
      }
    } catch (_) {
      username = null;
      token = null;
    }
    booting = false;
    notifyListeners();
    if (loggedIn) unawaited(loadChannels());
  }

  Future<void> login(String user, String password) async {
    if (loginBusy || user.trim().isEmpty || password.isEmpty) return;
    loginBusy = true;
    loginError = null;
    sessionExpired = false;
    notifyListeners();
    final startEpoch = _epoch;
    try {
      final authToken = await api.login(user.trim(), password);
      if (startEpoch != _epoch) return;
      await local.saveSession(user.trim(), authToken);
      final savedDrafts = await local.readDrafts(user.trim());
      final savedOutbox = await local.readOutbox(user.trim());
      if (startEpoch != _epoch) return;
      username = user.trim();
      token = authToken;
      drafts = savedDrafts;
      channels = [];
      chats.clear();
      for (final entry in savedOutbox.entries) {
        stateFor(entry.key).outgoing = entry.value;
      }
      selectedChannel = null;
      notifyListeners();
      unawaited(loadChannels());
    } on ApiFailure catch (e) {
      if (startEpoch == _epoch) loginError = e.kind;
    } catch (_) {
      if (startEpoch == _epoch) loginError = FailureKind.server;
    } finally {
      if (startEpoch == _epoch) {
        loginBusy = false;
        notifyListeners();
      }
    }
  }

  Future<void> logout({bool expired = false}) async {
    if (!loggedIn) return;
    final oldUser = username!;
    final oldToken = token!;
    _epoch++;
    username = null;
    token = null;
    selectedChannel = null;
    channels = [];
    chats.clear();
    drafts = {};
    channelsError = null;
    channelsLoading = false;
    sessionExpired = expired;
    loginBusy = false;
    notifyListeners();
    await _draftWrites;
    await _outboxWrites;
    await local.clearDrafts(oldUser);
    await local.clearOutbox(oldUser);
    await local.clearSession();
    if (!expired) unawaited(api.logout(oldToken));
  }

  void _failure(ApiFailure error) {
    if (error.kind == FailureKind.unauthorized) {
      unawaited(logout(expired: true));
    }
  }

  Future<void> loadChannels() async {
    if (!loggedIn || channelsLoading) return;
    final epoch = _epoch;
    final authToken = token!;
    channelsLoading = true;
    channelsError = null;
    notifyListeners();
    try {
      final result = await api.channels(authToken);
      if (!_active(epoch)) return;
      channels = result;
    } on ApiFailure catch (e) {
      if (!_active(epoch)) return;
      channelsError = e.kind;
      _failure(e);
    } finally {
      if (_active(epoch)) {
        channelsLoading = false;
        notifyListeners();
      }
    }
  }

  void selectChannel(String? channel) {
    selectedChannel = channel;
    notifyListeners();
    if (channel != null &&
        !stateFor(channel).loaded &&
        !stateFor(channel).loading) {
      unawaited(loadMessages(channel));
    }
  }

  Future<void> loadMessages(String channel, {bool refresh = false}) async {
    if (!loggedIn) return;
    final state = stateFor(channel);
    if (state.loading) return;
    final epoch = _epoch;
    final authToken = token!;
    state.loading = true;
    state.error = null;
    notifyListeners();
    try {
      final page = await api.messages(channel, authToken);
      if (!_active(epoch)) return;
      final byId = <String, ChatMessage>{
        if (refresh)
          for (final m in state.messages) m.id: m,
        for (final m in page) m.id: m,
      };
      state.messages = byId.values.toList()
        ..sort(
          (a, b) =>
              (int.tryParse(b.id) ?? 0).compareTo(int.tryParse(a.id) ?? 0),
        );
      state.loaded = true;
      if (!refresh || state.messages.length <= page.length) {
        state.hasMore = page.length == 20;
      }
    } on ApiFailure catch (e) {
      if (!_active(epoch)) return;
      state.error = e.kind;
      _failure(e);
    } finally {
      if (_active(epoch)) {
        state.loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadOlder(String channel) async {
    if (!loggedIn) return;
    final state = stateFor(channel);
    if (state.loadingOlder || !state.hasMore || state.messages.isEmpty) return;
    final oldest = int.tryParse(state.messages.last.id);
    if (oldest == null) return;
    final epoch = _epoch;
    final authToken = token!;
    state.loadingOlder = true;
    state.olderError = null;
    notifyListeners();
    try {
      final page = await api.messages(channel, authToken, before: oldest);
      if (!_active(epoch)) return;
      final byId = <String, ChatMessage>{
        for (final m in state.messages) m.id: m,
        for (final m in page) m.id: m,
      };
      state.messages = byId.values.toList()
        ..sort(
          (a, b) =>
              (int.tryParse(b.id) ?? 0).compareTo(int.tryParse(a.id) ?? 0),
        );
      state.hasMore = page.length == 20;
    } on ApiFailure catch (e) {
      if (!_active(epoch)) return;
      state.olderError = e.kind;
      _failure(e);
    } finally {
      if (_active(epoch)) {
        state.loadingOlder = false;
        notifyListeners();
      }
    }
  }

  void setDraft(String channel, String text) {
    if (!loggedIn) return;
    drafts[channel] = text;
    final user = username!;
    final snapshot = Map<String, String>.of(drafts);
    _draftWrites = _draftWrites.then((_) => local.saveDrafts(user, snapshot));
    notifyListeners();
  }

  void setScrollOffset(String channel, double offset) =>
      stateFor(channel).scrollOffset = offset;

  Future<void> _persistOutbox() {
    if (!loggedIn) return Future.value();
    final user = username!;
    final snapshot = <String, List<OutgoingMessage>>{
      for (final entry in chats.entries)
        if (entry.value.outgoing.any((m) => m.status != DeliveryStatus.sent))
          entry.key: entry.value.outgoing
              .where((m) => m.status != DeliveryStatus.sent)
              .toList(),
    };
    _outboxWrites = _outboxWrites.then((_) => local.saveOutbox(user, snapshot));
    return _outboxWrites;
  }

  Future<void> send(String channel) async {
    if (!loggedIn) return;
    final state = stateFor(channel);
    final text = (drafts[channel] ?? '').trim();
    if (text.isEmpty || state.sending) return;
    final item = OutgoingMessage(
      'local-${DateTime.now().microsecondsSinceEpoch}-${++_outgoingSequence}',
      text,
      DeliveryStatus.sending,
    );
    state.outgoing.insert(0, item);
    state.sending = true;
    setDraft(channel, '');
    await _persistOutbox();
    await _submit(channel, item);
  }

  Future<void> retrySend(String channel, String localId) async {
    if (!loggedIn) return;
    final state = stateFor(channel);
    if (state.sending) return;
    final index = state.outgoing.indexWhere((m) => m.localId == localId);
    if (index < 0 ||
        state.outgoing[index].status != DeliveryStatus.unconfirmed) {
      return;
    }
    final item = state.outgoing[index].withStatus(DeliveryStatus.sending);
    state.outgoing[index] = item;
    state.sending = true;
    notifyListeners();
    await _persistOutbox();
    await _submit(channel, item);
  }

  Future<void> _submit(String channel, OutgoingMessage item) async {
    final epoch = _epoch;
    final authToken = token!;
    final user = username!;
    try {
      final id = await api.send(channel, user, authToken, item.text);
      if (!_active(epoch)) return;
      _replaceOutgoing(channel, item.localId, DeliveryStatus.sent, id);
      await _persistOutbox();
    } on ApiFailure catch (e) {
      if (!_active(epoch)) return;
      _replaceOutgoing(channel, item.localId, DeliveryStatus.unconfirmed);
      await _persistOutbox();
      _failure(e);
    } finally {
      if (_active(epoch)) {
        stateFor(channel).sending = false;
        notifyListeners();
      }
    }
  }

  void _replaceOutgoing(
    String channel,
    String localId,
    DeliveryStatus status, [
    String? id,
  ]) {
    final list = stateFor(channel).outgoing;
    final index = list.indexWhere((m) => m.localId == localId);
    if (index >= 0) list[index] = list[index].withStatus(status, id);
    notifyListeners();
  }

  void restoreDraft(String channel, String localId) {
    final list = stateFor(channel).outgoing;
    final index = list.indexWhere((m) => m.localId == localId);
    if (index < 0 || list[index].status != DeliveryStatus.unconfirmed) return;
    final text = list.removeAt(index).text;
    final existing = drafts[channel] ?? '';
    setDraft(channel, existing.isEmpty ? text : '$text\n$existing');
    unawaited(_persistOutbox());
  }
}
