import 'dart:io';

import 'package:channel_chat/src/data/account_store.dart';
import 'package:channel_chat/src/data/chat_gateway.dart';
import 'package:channel_chat/src/data/draft_store.dart';
import 'package:channel_chat/src/data/local_notifier.dart';
import 'package:channel_chat/src/data/media_cache.dart';
import 'package:channel_chat/src/data/session_store.dart';
import 'package:channel_chat/src/domain/chat_message.dart';
import 'package:channel_chat/src/presentation/chats_controller.dart';
import 'package:channel_chat/src/presentation/session_controller.dart';

class FakeChatGateway implements ChatGateway {
  Object? loginError;
  String loginToken = 'token';
  int loginCount = 0;
  int logoutCount = 0;
  int channelsCount = 0;
  int messageCount = 0;
  int sendCount = 0;
  List<String> channelList = const ['1@channel'];
  Object? channelsError;
  Object? sendError;
  String nextSendId = '100';
  final sentTexts = <String>[];

  Future<List<String>> Function()? channelsHandler;
  Future<MessagePage> Function(String channel, String? beforeId)?
  messagesHandler;
  Future<String> Function(String channel, String text)? sendHandler;

  @override
  Future<String> login(String name, String password) async {
    loginCount++;
    final error = loginError;
    if (error != null) throw error;
    return loginToken;
  }

  @override
  Future<void> logout(String token) async {
    logoutCount++;
  }

  @override
  Future<List<String>> channels(String token) async {
    channelsCount++;
    final handler = channelsHandler;
    if (handler != null) return handler();
    final error = channelsError;
    if (error != null) throw error;
    return channelList;
  }

  @override
  Future<MessagePage> messages(
    String token,
    String channel, {
    String? beforeId,
  }) async {
    messageCount++;
    final handler = messagesHandler;
    if (handler != null) return handler(channel, beforeId);
    return const MessagePage(messages: [], hasMore: false);
  }

  @override
  Future<String> send(
    String token,
    String channel,
    String from,
    String text,
  ) async {
    sendCount++;
    sentTexts.add(text);
    final handler = sendHandler;
    if (handler != null) return handler(channel, text);
    final error = sendError;
    if (error != null) throw error;
    return nextSendId;
  }
}

class MemorySessionStore implements SessionStore {
  StoredSession? saved;
  int clearCount = 0;

  @override
  Future<void> clear() async {
    saved = null;
    clearCount++;
  }

  @override
  Future<StoredSession?> read() async => saved;

  @override
  Future<void> write({required String token, required String user}) async {
    saved = StoredSession(token: token, user: user);
  }
}

class MemoryDraftStore implements DraftStore {
  final values = <String, String>{};
  int clearCount = 0;

  @override
  Future<void> clearUser(String user) async {
    clearCount++;
    final prefix = draftUserPrefix(user);
    values.removeWhere((key, _) => key.startsWith(prefix));
  }

  @override
  Future<String?> read(String user, String channel) async =>
      values[draftKey(user, channel)];

  @override
  Future<void> write(String user, String channel, String text) async {
    final key = draftKey(user, channel);
    if (text.isEmpty) {
      values.remove(key);
    } else {
      values[key] = text;
    }
  }
}

class MemoryAccountStore implements AccountStore {
  final channels = <String, List<String>>{};
  final threads = <String, CachedThread>{};
  final lastRead = <String, String>{};
  final muted = <String, Set<String>>{};
  final notified = <String, String>{};
  final queues = <String, List<QueuedOutgoing>>{};
  int clearCount = 0;

  String _k(String user, String suffix) => '$user::$suffix';

  @override
  Future<List<String>?> readChannels(String user) async => channels[user];

  @override
  Future<void> writeChannels(String user, List<String> list) async {
    channels[user] = list;
  }

  @override
  Future<CachedThread?> readThread(String user, String channel) async =>
      threads[_k(user, channel)];

  @override
  Future<void> writeThread(
    String user,
    String channel,
    CachedThread thread,
  ) async {
    threads[_k(user, channel)] = thread;
  }

  @override
  Future<String?> readLastReadId(String user, String channel) async =>
      lastRead[_k(user, channel)];

  @override
  Future<void> writeLastReadId(String user, String channel, String id) async {
    lastRead[_k(user, channel)] = id;
  }

  @override
  Future<Set<String>> readMuted(String user) async => {...?muted[user]};

  @override
  Future<void> writeMuted(String user, Set<String> value) async {
    muted[user] = {...value};
  }

  @override
  Future<String?> readNotifiedId(String user, String channel) async =>
      notified[_k(user, channel)];

  @override
  Future<void> writeNotifiedId(String user, String channel, String id) async {
    notified[_k(user, channel)] = id;
  }

  @override
  Future<List<QueuedOutgoing>> readQueue(String user) async =>
      [...?queues[user]];

  @override
  Future<void> writeQueue(String user, List<QueuedOutgoing> queue) async {
    queues[user] = [...queue];
  }

  @override
  Future<void> clearUser(String user) async {
    clearCount++;
    channels.remove(user);
    muted.remove(user);
    queues.remove(user);
    threads.removeWhere((key, _) => key.startsWith('$user::'));
    lastRead.removeWhere((key, _) => key.startsWith('$user::'));
    notified.removeWhere((key, _) => key.startsWith('$user::'));
  }
}

class FakeMediaCache implements MediaCache {
  int clearCount = 0;

  @override
  Future<void> clearUser(String user) async {
    clearCount++;
  }

  @override
  Future<void> ensureImage(String user, String link) async {}

  @override
  Future<void> ensureThumb(String user, String link) async {}

  @override
  Future<File?> imageFile(String user, String link) async => null;

  @override
  Future<File?> thumbFile(String user, String link) async => null;
}

class FakeLocalNotifier implements LocalNotifier {
  final shown = <({String channel, int count, String body})>[];
  int cancelCount = 0;
  int permissionCount = 0;
  String? launch;
  NotificationTap? onTap;

  @override
  Future<void> init({NotificationTap? onTap}) async {
    this.onTap = onTap;
  }

  @override
  Future<bool> requestPermission() async {
    permissionCount++;
    return true;
  }

  @override
  Future<void> showChannelUpdate({
    required String channel,
    required int count,
    required String body,
  }) async {
    shown.add((channel: channel, count: count, body: body));
  }

  @override
  Future<void> cancelAll() async {
    cancelCount++;
  }

  @override
  Future<String?> launchChannel() async => launch;
}

ChatMessage message(String id, String text, {String from = 'ann'}) {
  return ChatMessage(id: id, from: from, text: text);
}

Future<SessionController> loggedInSession({
  FakeChatGateway? gateway,
  MemoryDraftStore? drafts,
  MemoryAccountStore? account,
  FakeMediaCache? media,
  FakeLocalNotifier? notifier,
}) async {
  final session = SessionController(
    gateway: gateway ?? FakeChatGateway(),
    store: MemorySessionStore(),
    drafts: drafts ?? MemoryDraftStore(),
    account: account ?? MemoryAccountStore(),
    media: media ?? FakeMediaCache(),
    notifier: notifier ?? FakeLocalNotifier(),
  );
  await session.login('ann', 'secret');
  return session;
}

ChatsController buildChats({
  required SessionController session,
  required FakeChatGateway gateway,
  MemoryDraftStore? drafts,
  MemoryAccountStore? account,
  FakeMediaCache? media,
  FakeLocalNotifier? notifier,
}) {
  return ChatsController(
    session: session,
    gateway: gateway,
    drafts: drafts ?? MemoryDraftStore(),
    account: account ?? MemoryAccountStore(),
    media: media ?? FakeMediaCache(),
    notifier: notifier ?? FakeLocalNotifier(),
    pollInterval: const Duration(days: 1),
  );
}
