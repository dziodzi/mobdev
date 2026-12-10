import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';

class ChatApi {
  final http.Client client;
  static const base = 'https://faerytea.name';
  ChatApi(this.client);

  Uri uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$base$path').replace(queryParameters: query);

  Uri imageUri(String path, {bool thumb = false}) => uri(
    '/${thumb ? 'thumb' : 'img'}/${path.split('/').map(Uri.encodeComponent).join('/')}',
  );

  Future<http.Response> _request(
    Future<http.Response> Function() call, {
    bool login = false,
  }) async {
    try {
      final response = await call().timeout(const Duration(seconds: 15));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw ApiFailure(
          login ? FailureKind.credentials : FailureKind.unauthorized,
        );
      }
      if (login && response.statusCode == 400) {
        throw const ApiFailure(FailureKind.credentials);
      }
      throw const ApiFailure(FailureKind.server);
    } on ApiFailure {
      rethrow;
    } on IOException {
      throw const ApiFailure(FailureKind.network);
    } on TimeoutException {
      throw const ApiFailure(FailureKind.network);
    } on http.ClientException {
      throw const ApiFailure(FailureKind.network);
    }
  }

  Future<String> login(String username, String password) async {
    final response = await _request(
      () => client.post(
        uri('/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'name': username, 'pwd': password}),
      ),
      login: true,
    );
    return response.body.trim();
  }

  Future<List<String>> channels(String token) async {
    final response = await _request(
      () => client.get(uri('/channels'), headers: {'X-Auth-Token': token}),
    );
    try {
      return (jsonDecode(response.body) as List)
          .map((e) => e.toString())
          .toList();
    } catch (_) {
      throw const ApiFailure(FailureKind.server);
    }
  }

  Future<List<ChatMessage>> messages(
    String channel,
    String token, {
    int? before,
  }) async {
    final query = {
      'limit': '20',
      'reverse': 'true',
      if (before != null) 'lastKnownId': '$before',
    };
    final response = await _request(
      () => client.get(
        uri('/channel/${Uri.encodeComponent(channel)}', query),
        headers: {'X-Auth-Token': token},
      ),
    );
    try {
      return (jsonDecode(response.body) as List)
          .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      throw const ApiFailure(FailureKind.server);
    }
  }

  Future<String> send(
    String channel,
    String username,
    String token,
    String text,
  ) async {
    final response = await _request(
      () => client.post(
        uri('/messages'),
        headers: {'Content-Type': 'application/json', 'X-Auth-Token': token},
        body: jsonEncode({
          'from': username,
          'to': channel,
          'data': {
            'Text': {'text': text},
          },
        }),
      ),
    );
    return response.body.trim().replaceAll('"', '');
  }

  Future<void> logout(String token) async {
    try {
      await client
          .post(uri('/logout'), headers: {'X-Auth-Token': token})
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }
}
