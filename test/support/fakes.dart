import 'package:channel_chat/src/data/chat_gateway.dart';
import 'package:channel_chat/src/data/draft_store.dart';
import 'package:channel_chat/src/data/session_store.dart';
import 'package:channel_chat/src/domain/chat_message.dart';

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

ChatMessage message(String id, String text) {
  return ChatMessage(id: id, from: 'ann', text: text);
}
