import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/account_store.dart';
import '../data/chat_gateway.dart';
import '../data/draft_store.dart';
import '../data/local_notifier.dart';
import '../data/media_cache.dart';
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
  bool hasCache = false;
  bool hasOlder = true;
  bool atBottom = true;
  bool showJumpToLatest = false;
  int unreadCount = 0;
  bool muted = false;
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
    required this.account,
    required this.media,
    required this.notifier,
    this.pollInterval = const Duration(seconds: 30),
    this.notificationBody,
  }) : user = session.user ?? '';

  final SessionController session;
  final ChatGateway gateway;
  final DraftStore drafts;
  final AccountStore account;
  final MediaCache media;
  final LocalNotifier notifier;
  final Duration pollInterval;
  final String Function(int count)? notificationBody;
  final String user;

  final _threads = <String, ChannelThread>{};
  final _draining = <String>{};
  final _notifiedIds = <String, String>{};
  final _lastReadIds = <String, String>{};
  Set<String> _muted = {};
  List<QueuedOutgoing> _queue = [];
  Timer? _pollTimer;
  Future<void>? _pollInFlight;
  bool _permissionAsked = false;
  int _localSeq = 0;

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
    await _restoreLocal();
    _pollTimer = Timer.periodic(pollInterval, (_) => unawaited(pollNow()));
    unawaited(refreshChannels());
    unawaited(drainQueue());
    unawaited(pollNow());
  }

  Future<void> pollNow() async {
    if (_disposed || session.token == null) return;
    final existing = _pollInFlight;
    if (existing != null) return existing;
    final run = _poll();
    _pollInFlight = run;
    try {
      await run;
    } finally {
      if (identical(_pollInFlight, run)) _pollInFlight = null;
    }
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
      await account.writeChannels(user, list);
      for (final channel in list) {
        _ensure(channel);
      }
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
    await _hydrateThread(thread);
    await _bindDraft(thread);
    if (_disposed || selected != channel) return;
    if (thread.atBottom) await _markRead(channel);
    if (!thread.loaded && !thread.loading) {
      await loadLatest(channel);
    }
  }

  Future<void> loadLatest(String channel, {bool fromPoll = false}) async {
    final thread = _ensure(channel);
    final token = session.token;
    final epoch = session.epoch;
    if (_disposed || token == null) return;
    if (thread.loading && fromPoll) return;
    await _hydrateThread(thread);
    final request = ++thread.latestToken;
    final hadServerMessages = thread.messages.any(
      (message) => int.tryParse(message.id) != null,
    );
    final firstNetworkLoad = !thread.loaded && !thread.hasCache;
    thread.loading = true;
    _notify();
    try {
      final page = await gateway.messages(token, channel);
      if (!_latest(thread, request, epoch)) return;
      final beforeIds = {
        for (final message in thread.messages) message.id,
      };
      thread.messages = _merge(thread.messages, page.messages);
      if (!hadServerMessages) thread.hasOlder = page.hasMore;
      thread.loaded = true;
      thread.hasCache = true;
      thread.loadError = null;
      thread.loadFailedOlder = false;
      await _persistThread(thread);
      unawaited(_prefetchMedia(thread.messages));
      await _handleIncoming(
        channel,
        thread,
        beforeIds: beforeIds,
        firstNetworkLoad: firstNetworkLoad,
        fromPoll: fromPoll,
      );
    } on ChatException catch (error) {
      if (_unauthorized(error, epoch) || !_latest(thread, request, epoch)) {
        return;
      }
      thread.loadError = error.kind;
      thread.loadFailedOlder = false;
      if (!thread.hasCache && !thread.loaded) {
        // offline stub stays empty
      }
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
        thread.loadingOlder ||
        thread.loading) {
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
      await _persistThread(thread);
      unawaited(_prefetchMedia(thread.messages));
      _recomputeUnread(channel, thread);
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

  void setAtBottom(String channel, bool atBottom) {
    final thread = _threads[channel];
    if (thread == null || _disposed) return;
    thread.atBottom = atBottom;
    if (atBottom && selected == channel) {
      thread.showJumpToLatest = false;
      unawaited(_markRead(channel));
    }
    _notify();
  }

  Future<void> jumpToLatest(String channel) async {
    final thread = _threads[channel];
    if (thread == null || _disposed) return;
    thread.atBottom = true;
    thread.showJumpToLatest = false;
    if (thread.scroll.hasClients) {
      await thread.scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
    await _markRead(channel);
    _notify();
  }

  Future<void> setMuted(String channel, bool muted) async {
    if (_disposed) return;
    if (muted) {
      _muted.add(channel);
    } else {
      _muted.remove(channel);
    }
    _ensure(channel).muted = muted;
    await account.writeMuted(user, _muted);
    _notify();
  }

  Future<void> send(String channel) => _enqueueOutgoing(channel);

  Future<void> retrySend(String channel, String messageId) =>
      _enqueueOutgoing(channel, existingId: messageId, forceRetry: true);

  void returnToEditor(String channel, String messageId) {
    final thread = _threads[channel];
    if (thread == null || _disposed) return;
    final message = _find(thread.messages, messageId);
    final failed = message?.text;
    if (failed == null) return;
    if (message!.outgoing != OutgoingStatus.queued &&
        message.outgoing != OutgoingStatus.unconfirmed) {
      return;
    }
    final current = thread.input.text.trim();
    if (current.isNotEmpty && current != failed.trim()) return;
    thread.input.text = failed;
    thread.messages = [
      for (final item in thread.messages)
        if (item.id != messageId) item,
    ];
    _queue = [for (final item in _queue) if (item.id != messageId) item];
    unawaited(account.writeQueue(user, _queue));
    if (thread.sendError != null &&
        !thread.messages.any(
          (item) => item.outgoing == OutgoingStatus.unconfirmed,
        )) {
      thread.sendError = null;
    }
    _notify();
  }

  void cancelQueued(String channel, String messageId) {
    final thread = _threads[channel];
    if (thread == null || _disposed) return;
    final message = _find(thread.messages, messageId);
    if (message == null) return;
    if (message.outgoing != OutgoingStatus.queued &&
        message.outgoing != OutgoingStatus.unconfirmed) {
      return;
    }
    thread.messages = [
      for (final item in thread.messages)
        if (item.id != messageId) item,
    ];
    _queue = [for (final item in _queue) if (item.id != messageId) item];
    unawaited(account.writeQueue(user, _queue));
    if (!thread.messages.any(
      (item) => item.outgoing == OutgoingStatus.unconfirmed,
    )) {
      thread.sendError = null;
    }
    _notify();
    unawaited(drainQueue());
  }

  Future<void> drainQueue() async {
    if (_disposed || session.token == null) return;
    final channels = {
      for (final item in _queue)
        if (item.status == OutgoingStatus.queued ||
            item.status == OutgoingStatus.unconfirmed)
          item.channel,
    };
    await Future.wait([for (final channel in channels) _drainChannel(channel)]);
  }

  Future<void> _enqueueOutgoing(
    String channel, {
    String? existingId,
    bool forceRetry = false,
  }) async {
    final thread = _ensure(channel);
    if (_disposed) return;
    final existing = existingId == null
        ? null
        : _find(thread.messages, existingId);
    final raw = existing?.text ?? thread.input.text;
    final text = raw.trim();
    if (text.isEmpty) return;
    if (existing != null &&
        existing.outgoing == OutgoingStatus.unconfirmed &&
        !forceRetry) {
      return;
    }
    final localId =
        existing?.id ??
        'local-${DateTime.now().microsecondsSinceEpoch}-${++_localSeq}';
    final message = ChatMessage(
      id: localId,
      from: user,
      text: text,
      outgoing: OutgoingStatus.queued,
    );
    if (existing == null) {
      thread.messages = [...thread.messages, message];
      _queue = [
        ..._queue,
        QueuedOutgoing(
          id: localId,
          channel: channel,
          text: text,
          status: OutgoingStatus.queued,
        ),
      ];
    } else {
      thread.messages = _replace(thread.messages, localId, (_) => message);
      _queue = [
        for (final item in _queue)
          if (item.id == localId)
            item.copyWith(text: text, status: OutgoingStatus.queued)
          else
            item,
      ];
      if (!_queue.any((item) => item.id == localId)) {
        _queue = [
          ..._queue,
          QueuedOutgoing(
            id: localId,
            channel: channel,
            text: text,
            status: OutgoingStatus.queued,
          ),
        ];
      }
    }
    if (thread.input.text.trim() == text) thread.input.clear();
    thread.sendError = null;
    await account.writeQueue(user, _queue);
    _notify();
    await _drainChannel(channel);
  }

  Future<void> _drainChannel(String channel) async {
    if (_disposed || session.token == null) return;
    if (_draining.contains(channel)) return;
    _draining.add(channel);
    try {
      while (!_disposed && session.token != null) {
        final thread = _ensure(channel);
        if (thread.messages.any(
          (item) => item.outgoing == OutgoingStatus.unconfirmed,
        )) {
          return;
        }
        final nextIndex = _queue.indexWhere(
          (item) =>
              item.channel == channel && item.status == OutgoingStatus.queued,
        );
        if (nextIndex < 0) return;
        final item = _queue[nextIndex];
        final token = session.token;
        if (token == null) return;
        final epoch = session.epoch;
        thread.sending = true;
        thread.messages = _replace(thread.messages, item.id, (message) {
          return ChatMessage(
            id: message.id,
            from: message.from,
            text: message.text,
            outgoing: OutgoingStatus.sending,
          );
        });
        _queue = [
          for (final entry in _queue)
            if (entry.id == item.id)
              entry.copyWith(status: OutgoingStatus.sending)
            else
              entry,
        ];
        await account.writeQueue(user, _queue);
        _notify();
        try {
          final serverId = await gateway.send(
            token,
            channel,
            user,
            item.text,
          );
          if (!_alive(epoch)) return;
          thread.messages = _merge(
            _replace(thread.messages, item.id, (message) {
              return ChatMessage(
                id: serverId,
                from: message.from,
                text: message.text,
                outgoing: OutgoingStatus.sent,
              );
            }),
            const [],
          );
          _queue = [for (final entry in _queue) if (entry.id != item.id) entry];
          thread.sendError = null;
          await account.writeQueue(user, _queue);
          await _persistThread(thread);
          _notify();
          try {
            final page = await gateway.messages(session.token ?? token, channel);
            if (!_alive(epoch)) return;
            thread.messages = _merge(thread.messages, page.messages);
            thread.loaded = true;
            thread.hasCache = true;
            thread.loadError = null;
            await _persistThread(thread);
          } on ChatException catch (error) {
            if (_unauthorized(error, epoch)) return;
          }
        } on ChatException catch (error) {
          if (_unauthorized(error, epoch) || !_alive(epoch)) return;
          final nextStatus = error.kind == ChatErrorKind.offline
              ? OutgoingStatus.queued
              : OutgoingStatus.unconfirmed;
          thread.messages = _replace(thread.messages, item.id, (message) {
            return ChatMessage(
              id: message.id,
              from: message.from,
              text: message.text,
              outgoing: nextStatus,
            );
          });
          _queue = [
            for (final entry in _queue)
              if (entry.id == item.id)
                entry.copyWith(status: nextStatus)
              else
                entry,
          ];
          thread.sendError = nextStatus == OutgoingStatus.unconfirmed
              ? error.kind
              : null;
          await account.writeQueue(user, _queue);
          return;
        } finally {
          if (_alive(epoch)) {
            thread.sending = false;
            _notify();
          }
        }
      }
    } finally {
      _draining.remove(channel);
    }
  }

  Future<void> _poll() async {
    final epoch = session.epoch;
    final token = session.token;
    if (_disposed || token == null) return;
    await refreshChannels();
    if (!_alive(epoch)) return;
    final targets = [...channels];
    for (final channel in targets) {
      if (!_alive(epoch)) return;
      final thread = _ensure(channel);
      if (thread.loading) continue;
      await loadLatest(channel, fromPoll: true);
    }
    await drainQueue();
  }

  Future<void> _handleIncoming(
    String channel,
    ChannelThread thread, {
    required Set<String> beforeIds,
    required bool firstNetworkLoad,
    required bool fromPoll,
  }) async {
    final maxId = _newestServerId(thread.messages);
    final newcomers = [
      for (final message in thread.messages)
        if (int.tryParse(message.id) != null && !beforeIds.contains(message.id))
          message,
    ];
    final notifyCandidates = [
      for (final message in newcomers)
        if (message.from != user && message.outgoing == null) message,
    ];

    if (firstNetworkLoad) {
      if (maxId != null) {
        _notifiedIds[channel] = maxId;
        await account.writeNotifiedId(user, channel, maxId);
      }
      if (selected == channel && thread.atBottom) {
        await _markRead(channel);
      } else {
        _recomputeUnread(channel, thread);
      }
      return;
    }

    final notifiedFloor = _notifiedIds[channel];
    final freshForNotify = [
      for (final message in notifyCandidates)
        if (_isNewer(message.id, notifiedFloor)) message,
    ];

    if (selected == channel) {
      if (thread.atBottom) {
        await _markRead(channel);
      } else if (freshForNotify.isNotEmpty) {
        thread.showJumpToLatest = true;
        _recomputeUnread(channel, thread);
      } else {
        _recomputeUnread(channel, thread);
      }
    } else {
      _recomputeUnread(channel, thread);
      if (fromPoll &&
          freshForNotify.isNotEmpty &&
          !_muted.contains(channel)) {
        await _ensurePermission();
        await notifier.showChannelUpdate(
          channel: channel,
          count: freshForNotify.length,
          body: notificationBody?.call(freshForNotify.length) ??
              '${freshForNotify.length}',
        );
      }
    }

    if (maxId != null && _isNewer(maxId, notifiedFloor)) {
      _notifiedIds[channel] = maxId;
      await account.writeNotifiedId(user, channel, maxId);
    }
  }

  Future<void> _markRead(String channel) async {
    final thread = _threads[channel];
    if (thread == null) return;
    final maxId = _newestServerId(thread.messages);
    if (maxId != null) {
      _lastReadIds[channel] = maxId;
      await account.writeLastReadId(user, channel, maxId);
    }
    thread.unreadCount = 0;
    thread.showJumpToLatest = false;
  }

  void _recomputeUnread(String channel, ChannelThread thread) {
    final lastRead = _lastReadIds[channel];
    var count = 0;
    for (final message in thread.messages) {
      if (int.tryParse(message.id) == null) continue;
      if (message.from == user) continue;
      if (message.outgoing != null) continue;
      if (_isNewer(message.id, lastRead)) count++;
    }
    thread.unreadCount = count;
  }

  Future<void> _restoreLocal() async {
    final cachedChannels = await account.readChannels(user);
    if (cachedChannels != null && cachedChannels.isNotEmpty) {
      channels = cachedChannels;
    }
    _muted = await account.readMuted(user);
    _queue = await account.readQueue(user);
    for (final channel in channels) {
      final thread = _ensure(channel);
      thread.muted = _muted.contains(channel);
      final lastRead = await account.readLastReadId(user, channel);
      if (lastRead != null) _lastReadIds[channel] = lastRead;
      final notified = await account.readNotifiedId(user, channel);
      if (notified != null) _notifiedIds[channel] = notified;
      await _hydrateThread(thread);
      _recomputeUnread(channel, thread);
    }
    for (final item in _queue) {
      final thread = _ensure(item.channel);
      if (_find(thread.messages, item.id) != null) continue;
      thread.messages = [
        ...thread.messages,
        ChatMessage(
          id: item.id,
          from: user,
          text: item.text,
          outgoing: item.status,
        ),
      ];
    }
    _notify();
  }

  Future<void> _hydrateThread(ChannelThread thread) async {
    if (thread.loaded || thread.hasCache || thread.messages.isNotEmpty) {
      thread.muted = _muted.contains(thread.channel);
      return;
    }
    final cached = await account.readThread(user, thread.channel);
    if (cached == null) {
      thread.muted = _muted.contains(thread.channel);
      return;
    }
    thread.messages = cached.messages;
    thread.hasOlder = cached.hasOlder;
    thread.hasCache = true;
    thread.loaded = true;
    thread.muted = _muted.contains(thread.channel);
    _recomputeUnread(thread.channel, thread);
  }

  Future<void> _persistThread(ChannelThread thread) {
    final durable = [
      for (final message in thread.messages)
        if (message.outgoing == null || message.outgoing == OutgoingStatus.sent)
          ChatMessage(
            id: message.id,
            from: message.from,
            text: message.text,
            imageLink: message.imageLink,
          ),
    ];
    return account.writeThread(
      user,
      thread.channel,
      CachedThread(messages: durable, hasOlder: thread.hasOlder),
    );
  }

  Future<void> _prefetchMedia(List<ChatMessage> messages) async {
    for (final message in messages) {
      final link = message.imageLink;
      if (link == null) continue;
      try {
        await media.ensureThumb(user, link);
      } catch (_) {}
    }
  }

  Future<void> _ensurePermission() async {
    if (_permissionAsked) return;
    _permissionAsked = true;
    await notifier.requestPermission();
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
    _pollTimer?.cancel();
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

String? _newestServerId(List<ChatMessage> messages) {
  String? newest;
  int? value;
  for (final message in messages) {
    final parsed = int.tryParse(message.id);
    if (parsed == null) continue;
    if (value == null || parsed > value) {
      value = parsed;
      newest = message.id;
    }
  }
  return newest;
}

bool _isNewer(String id, String? floor) {
  if (floor == null) return true;
  final left = int.tryParse(id);
  final right = int.tryParse(floor);
  if (left == null || right == null) return id != floor;
  return left > right;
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
