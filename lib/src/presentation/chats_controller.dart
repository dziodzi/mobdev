import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/chat_gateway.dart';
import '../data/draft_store.dart';
import '../domain/chat_exception.dart';
import '../domain/chat_message.dart';
import 'session_controller.dart';

class ChannelThread {
  ChannelThread(this.channel);

  final String channel;
  final TextEditingController input = TextEditingController();
  final ScrollController scroll = ScrollController();
  List<ChatMessage> messages = const [];
  bool loading = false;
  bool loadingOlder = false;
  bool sending = false;
  bool loaded = false;
  bool hasOlder = true;
  ChatErrorKind? loadError;
  ChatErrorKind? sendError;
  bool loadFailedOlder = false;
  int latestToken = 0;
  int olderToken = 0;
  bool draftBound = false;
  Future<void> draftChain = Future<void>.value();
}

class ChatsController extends ChangeNotifier {
  ChatsController({
    required this.session,
    required this.gateway,
    required this.drafts,
  }) : user = session.user ?? '';

  final SessionController session;
  final ChatGateway gateway;
  final DraftStore drafts;
  final String user;

  final _threads = <String, ChannelThread>{};
  List<String> channels = const [];
  String? selected;
  bool channelsLoading = false;
  ChatErrorKind? channelsError;
  bool _started = false;
  bool _disposed = false;

  ChannelThread? threadFor(String channel) => _threads[channel];

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refreshChannels();
  }

  Future<void> refreshChannels() async {
    final epoch = session.epoch;
    final token = session.token;
    if (_disposed || token == null) return;
    final hadChannels = channels.isNotEmpty;
    if (!hadChannels) channelsLoading = true;
    _notify();
    try {
      final list = await gateway.channels(token);
      if (!_alive(epoch)) return;
      channels = list;
      channelsError = null;
    } on ChatException catch (error) {
      if (_unauthorized(error, epoch) || !_alive(epoch)) return;
      channelsError = error.kind;
    } finally {
      if (_alive(epoch)) {
        channelsLoading = false;
        _notify();
      }
    }
  }

  Future<void> select(String? channel) async {
    selected = channel;
    if (channel != null) _ensure(channel);
    _notify();
    if (channel == null || _disposed) return;
    final thread = _threads[channel]!;
    await _bindDraft(thread);
    if (_disposed || selected != channel || thread.loaded || thread.loading) {
      return;
    }
    await loadLatest(channel);
  }

  Future<void> loadLatest(String channel) async {
    final thread = _ensure(channel);
    final token = session.token;
    final epoch = session.epoch;
    final request = ++thread.latestToken;
    if (_disposed || token == null) return;
    final hadServerMessages = thread.messages.any(
      (message) => int.tryParse(message.id) != null,
    );
    thread.loading = true;
    _notify();
    try {
      final page = await gateway.messages(token, channel);
      if (!_latest(thread, request, epoch)) return;
      thread.messages = _merge(thread.messages, page.messages);
      if (!hadServerMessages) thread.hasOlder = page.hasMore;
      thread.loaded = true;
      thread.loadError = null;
      thread.loadFailedOlder = false;
    } on ChatException catch (error) {
      if (_unauthorized(error, epoch) || !_latest(thread, request, epoch)) {
        return;
      }
      thread.loadError = error.kind;
      thread.loadFailedOlder = false;
    } finally {
      if (_latest(thread, request, epoch)) {
        thread.loading = false;
        _notify();
      }
    }
  }

  Future<bool> loadOlder(String channel) async {
    final thread = _threads[channel];
    final token = session.token;
    if (thread == null ||
        token == null ||
        _disposed ||
        !thread.hasOlder ||
        thread.loadingOlder) {
      return false;
    }
    final beforeId = _oldestServerId(thread.messages);
    if (beforeId == null) return false;
    final epoch = session.epoch;
    final request = ++thread.olderToken;
    thread.loadingOlder = true;
    _notify();
    try {
      final page = await gateway.messages(token, channel, beforeId: beforeId);
      if (!_older(thread, request, epoch)) return false;
      thread.messages = _merge(thread.messages, page.messages);
      final oldest = _oldestServerId(thread.messages);
      thread.hasOlder = page.hasMore && oldest != beforeId;
      thread.loadError = null;
      thread.loadFailedOlder = false;
    } on ChatException catch (error) {
      if (_unauthorized(error, epoch) || !_older(thread, request, epoch)) {
        return false;
      }
      thread.loadError = error.kind;
      thread.loadFailedOlder = true;
    } finally {
      if (_older(thread, request, epoch)) {
        thread.loadingOlder = false;
        _notify();
      }
    }
    return true;
  }

  Future<void> send(String channel) => _send(channel);

  Future<void> retrySend(String channel, String messageId) =>
      _send(channel, existingId: messageId);

  void returnToEditor(String channel, String messageId) {
    final thread = _threads[channel];
    if (thread == null || _disposed) return;
    final message = _find(thread.messages, messageId);
    final failed = message?.text;
    if (failed == null) return;
    final current = thread.input.text.trim();
    if (current.isNotEmpty && current != failed.trim()) return;
    thread.input.text = failed;
    thread.messages = [
      for (final item in thread.messages)
        if (item.id != messageId) item,
    ];
    if (thread.sendError != null &&
        !thread.messages.any(
          (item) => item.outgoing == OutgoingStatus.unconfirmed,
        )) {
      thread.sendError = null;
    }
    _notify();
  }

  Future<void> _send(String channel, {String? existingId}) async {
    final thread = _threads[channel];
    final token = session.token;
    if (thread == null || token == null || _disposed || thread.sending) return;
    final existing = existingId == null
        ? null
        : _find(thread.messages, existingId);
    final raw = existing?.text ?? thread.input.text;
    final text = raw.trim();
    if (text.isEmpty) return;
    final localId =
        existing?.id ?? 'local-${DateTime.now().microsecondsSinceEpoch}';
    thread.sending = true;
    thread.messages = existing == null
        ? [
            ...thread.messages,
            ChatMessage(
              id: localId,
              from: user,
              text: text,
              outgoing: OutgoingStatus.sending,
            ),
          ]
        : _replace(thread.messages, localId, (message) {
            return ChatMessage(
              id: message.id,
              from: message.from,
              text: text,
              outgoing: OutgoingStatus.sending,
            );
          });
    final epoch = session.epoch;
    _notify();
    try {
      final serverId = await gateway.send(token, channel, user, text);
      if (!_alive(epoch)) return;
      thread.messages = _merge(
        _replace(thread.messages, localId, (message) {
          return ChatMessage(
            id: serverId,
            from: message.from,
            text: message.text,
            outgoing: OutgoingStatus.sent,
          );
        }),
        const [],
      );
      thread.sendError = null;
      if (thread.input.text.trim() == text) thread.input.clear();
      _notify();
      try {
        final page = await gateway.messages(session.token ?? token, channel);
        if (!_alive(epoch)) return;
        thread.messages = _merge(thread.messages, page.messages);
        thread.loaded = true;
        thread.loadError = null;
      } on ChatException catch (error) {
        if (_unauthorized(error, epoch)) return;
      }
    } on ChatException catch (error) {
      if (_unauthorized(error, epoch) || !_alive(epoch)) return;
      thread.messages = _replace(thread.messages, localId, (message) {
        return ChatMessage(
          id: message.id,
          from: message.from,
          text: message.text,
          outgoing: OutgoingStatus.unconfirmed,
        );
      });
      thread.sendError = error.kind;
    } finally {
      if (_alive(epoch)) {
        thread.sending = false;
        _notify();
      }
    }
  }

  Future<void> _bindDraft(ChannelThread thread) async {
    if (thread.draftBound) return;
    thread.draftBound = true;
    final saved = await drafts.read(user, thread.channel);
    if (_disposed) return;
    thread.input.addListener(() {
      final text = thread.input.text;
      thread.draftChain = thread.draftChain.then((_) async {
        if (_disposed) return;
        await drafts.write(user, thread.channel, text);
      });
    });
    if (thread.input.text.isEmpty && saved != null && saved.isNotEmpty) {
      thread.input.text = saved;
    }
  }

  ChannelThread _ensure(String channel) =>
      _threads.putIfAbsent(channel, () => ChannelThread(channel));

  bool _unauthorized(ChatException error, int epoch) {
    if (error.kind != ChatErrorKind.unauthorized) return false;
    if (!_disposed && session.epoch == epoch) session.endSession();
    return true;
  }

  bool _alive(int epoch) => !_disposed && session.epoch == epoch;

  bool _latest(ChannelThread thread, int request, int epoch) =>
      _alive(epoch) && thread.latestToken == request;

  bool _older(ChannelThread thread, int request, int epoch) =>
      _alive(epoch) && thread.olderToken == request;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final thread in _threads.values) {
      thread.input.dispose();
      thread.scroll.dispose();
    }
    super.dispose();
  }
}

List<ChatMessage> _merge(
  List<ChatMessage> current,
  List<ChatMessage> incoming,
) {
  final byId = <String, ChatMessage>{
    for (final message in current) message.id: message,
  };
  for (final message in incoming) {
    final existing = byId[message.id];
    if (existing == null || existing.outgoing != null) {
      byId[message.id] = message;
    }
  }
  final merged = byId.values.toList()..sort(_byId);
  return merged;
}

int _byId(ChatMessage a, ChatMessage b) {
  final left = int.tryParse(a.id);
  final right = int.tryParse(b.id);
  if (left != null && right != null) return left.compareTo(right);
  if (left != null) return -1;
  if (right != null) return 1;
  return a.id.compareTo(b.id);
}

String? _oldestServerId(List<ChatMessage> messages) {
  String? oldest;
  int? value;
  for (final message in messages) {
    final parsed = int.tryParse(message.id);
    if (parsed == null) continue;
    if (value == null || parsed < value) {
      value = parsed;
      oldest = message.id;
    }
  }
  return oldest;
}

ChatMessage? _find(List<ChatMessage> messages, String id) {
  for (final message in messages) {
    if (message.id == id) return message;
  }
  return null;
}

List<ChatMessage> _replace(
  List<ChatMessage> messages,
  String id,
  ChatMessage Function(ChatMessage message) update,
) {
  return [
    for (final message in messages)
      if (message.id == id) update(message) else message,
  ];
}
