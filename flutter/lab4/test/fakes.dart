import 'dart:async';
import 'dart:convert';

import 'package:lab4/data/api/chat_api.dart';
import 'package:lab4/data/models/cached_chat.dart';
import 'package:lab4/data/models/chat_message.dart';
import 'package:lab4/data/storage/message_cache_store.dart';

/// Управляемый фейковый API: каждый вызов можно подвесить/завершить вручную.
class FakeChatApi implements ChatApi {
  final List<String> calls = [];
  final List<String> sentTexts = [];
  final List<String> loggedOut = [];

  /// Очередь ответов для channelMessages (по порядку вызовов).
  final List<Future<HistoryPage> Function(String channel, int? beforeId, int limit)>
      messageHandlers = [];

  Future<String> Function(String name, String password)? loginHandler;
  Future<List<String>> Function()? channelsHandler;
  Future<int> Function(String from, String to, String text)? sendHandler;
  Future<bool> Function(String username, String token)? probeHandler;

  final Completer<void> logoutCompleter = Completer<void>();
  bool logoutHangs = false;

  String lastLoginName = '';
  String lastLoginPassword = '';

  @override
  Future<String> login({required String name, required String password}) async {
    calls.add('login:$name');
    lastLoginName = name;
    lastLoginPassword = password;
    final handler = loginHandler;
    if (handler == null) return 'token-$name';
    return handler(name, password);
  }

  @override
  Future<List<String>> channels() {
    calls.add('channels');
    final handler = channelsHandler;
    if (handler == null) return Future.value(['1@channel', 'b@channel']);
    return handler();
  }

  @override
  Future<HistoryPage> channelMessages(
    String channel, {
    int? beforeId,
    int limit = 20,
  }) {
    calls.add('messages:$channel:before=$beforeId:limit=$limit');
    if (messageHandlers.isEmpty) {
      return Future.value(const HistoryPage(messages: [], hasMore: false));
    }
    final handler = messageHandlers.removeAt(0);
    return handler(channel, beforeId, limit);
  }

  @override
  Future<int> sendText({
    required String from,
    required String to,
    required String text,
  }) async {
    calls.add('send:$to');
    sentTexts.add(text);
    final handler = sendHandler;
    if (handler == null) return 1000;
    return handler(from, to, text);
  }

  @override
  Future<bool> isTokenValid({
    required String username,
    required String token,
  }) {
    calls.add('probe:$username');
    final handler = probeHandler;
    if (handler == null) return Future.value(true);
    return handler(username, token);
  }

  @override
  Future<void> logout() async {
    calls.add('logout');
    loggedOut.add('x');
    if (logoutHangs) await logoutCompleter.future;
  }

  @override
  String thumbUrl(String link) => 'https://test/thumb/$link';

  @override
  String imgUrl(String link) => 'https://test/img/$link';
}

ChatMessage msg(int id, String text, {String from = 'alice', String to = '1@channel'}) =>
    ChatMessage(
      id: id,
      from: from,
      to: to,
      time: DateTime.fromMillisecondsSinceEpoch(1700000000000 + id * 1000),
      text: text,
    );

HistoryPage page(List<int> ids, {bool hasMore = false, String prefix = 'm'}) =>
    HistoryPage(
      messages: [for (final id in ids) msg(id, '$prefix$id')],
      hasMore: hasMore,
    );

const unauthorized = ApiException(ApiErrorKind.unauthorized, statusCode: 401);
const network = ApiException(ApiErrorKind.network);
const server = ApiException(ApiErrorKind.server, statusCode: 503);
const indeterminate = ApiException(ApiErrorKind.indeterminate);

/// Кэш сообщений в памяти (поверх Map), разделённый по аккаунтам.
class MemoryMessageCacheStore implements MessageCacheStore {
  final Map<String, Map<String, CachedChat>> _chats = {};
  final Map<String, List<String>> _channels = {};

  @override
  Future<Map<String, CachedChat>> loadChats(String account) async =>
      Map<String, CachedChat>.of(_chats[account] ?? const {});

  @override
  Future<void> saveChat(String account, CachedChat chat) async {
    (_chats[account] ??= {})[chat.chat] = chat;
  }

  @override
  Future<void> removeChat(String account, String chat) async {
    _chats[account]?.remove(chat);
  }

  @override
  Future<List<String>?> loadChannels(String account) async =>
      _channels[account] == null ? null : List<String>.of(_channels[account]!);

  @override
  Future<void> saveChannels(String account, List<String> channels) async {
    _channels[account] = List<String>.of(channels);
  }

  @override
  Future<void> clearAccount(String account) async {
    _chats.remove(account);
    _channels.remove(account);
  }

  @override
  Future<int> sizeOf(String account) async {
    var total = 0;
    for (final c in (_chats[account] ?? const {}).values) {
      total += utf8.encode(jsonEncode(c.toJson())).length;
    }
    return total;
  }
}
