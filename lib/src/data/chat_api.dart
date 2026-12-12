import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/chat_exception.dart';
import '../domain/chat_message.dart';
import 'chat_gateway.dart';

const chatOrigin = 'https://faerytea.name';

String chatMediaUrl(String folder, String link) {
  final encoded = link.split('/').map(Uri.encodeComponent).join('/');
  return '$chatOrigin/$folder/$encoded';
}

class ChatApi implements ChatGateway {
  ChatApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  @override
  Future<String> login(String name, String password) async {
    final response = await _post('/login', {
      'name': name,
      'pwd': password,
    }, login: true);
    return _token(response.body);
  }

  @override
  Future<void> logout(String token) async {
    await _post('/logout', null, token: token);
  }

  @override
  Future<List<String>> channels(String token) async {
    final response = await _get('/channels', token: token);
    final decoded = _json(response.body);
    if (decoded is! List) throw const ChatException(ChatErrorKind.server);
    return [for (final item in decoded) '$item'];
  }

  @override
  Future<MessagePage> messages(
    String token,
    String channel, {
    String? beforeId,
  }) async {
    final query = <String, String>{'limit': '20', 'reverse': 'true'};
    if (beforeId != null) query['lastKnownId'] = beforeId;
    final uri = Uri.parse('$chatOrigin/channel/${Uri.encodeComponent(channel)}')
        .replace(queryParameters: query);
    final response = await _send(
      () => _client.get(uri, headers: {'X-Auth-Token': token}),
    );
    final decoded = _json(response.body);
    if (decoded is! List) throw const ChatException(ChatErrorKind.server);
    final messages = <ChatMessage>[];
    for (final item in decoded) {
      if (item is Map) {
        messages.add(ChatMessage.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    return MessagePage(messages: messages, hasMore: messages.length == 20);
  }

  @override
  Future<String> send(
    String token,
    String channel,
    String from,
    String text,
  ) async {
    final response = await _post('/messages', {
      'from': from,
      'to': channel,
      'data': {
        'Text': {'text': text},
      },
    }, token: token);
    return _token(response.body);
  }

  Future<http.Response> _get(String path, {required String token}) {
    return _send(
      () => _client.get(
        Uri.parse('$chatOrigin$path'),
        headers: {'X-Auth-Token': token},
      ),
    );
  }

  Future<http.Response> _post(
    String path,
    Map<String, Object?>? body, {
    String? token,
    bool login = false,
  }) {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null) headers['X-Auth-Token'] = token;
    return _send(
      () => _client.post(
        Uri.parse('$chatOrigin$path'),
        headers: headers,
        body: body == null ? null : jsonEncode(body),
      ),
      login: login,
    );
  }

  Future<http.Response> _send(
    Future<http.Response> Function() run, {
    bool login = false,
  }) async {
    try {
      final response = await run().timeout(const Duration(seconds: 20));
      final code = response.statusCode;
      if (code == 401 || code == 403) {
        throw ChatException(
          login ? ChatErrorKind.credentials : ChatErrorKind.unauthorized,
        );
      }
      if (code < 200 || code >= 300) {
        throw const ChatException(ChatErrorKind.server);
      }
      return response;
    } on ChatException {
      rethrow;
    } on TimeoutException {
      throw const ChatException(ChatErrorKind.offline);
    } on IOException {
      throw const ChatException(ChatErrorKind.offline);
    } on http.ClientException {
      throw const ChatException(ChatErrorKind.offline);
    }
  }

  Object _json(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const ChatException(ChatErrorKind.server);
    }
  }

  String _token(String body) {
    final raw = body.trim();
    if (raw.startsWith('"')) {
      final decoded = _json(raw);
      if (decoded is String && decoded.isNotEmpty) return decoded;
      throw const ChatException(ChatErrorKind.server);
    }
    if (raw.isEmpty) throw const ChatException(ChatErrorKind.server);
    return raw;
  }
}
