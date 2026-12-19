import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

enum Failure { credentials, expired, network, server, storage }

class Message {
  final int id;
  final String author, text;
  final String? link;
  const Message(this.id, this.author, this.text, [this.link]);
  factory Message.parse(Map<String, dynamic> json) {
    final data = json['data'];
    return Message(
      int.parse('${json['id']}'),
      json['from'],
      data['Text']?['text'] ?? '',
      data['Image']?['link'],
    );
  }
}

class Api {
  final http.Client client;
  Api(this.client);
  Future<T> request<T>(
    List<String> path,
    T Function(http.Response) parse, {
    String? token,
    Map<String, String>? query,
    Object? body,
  }) async {
    final url = Uri(
      scheme: 'https',
      host: 'faerytea.name',
      pathSegments: path,
      queryParameters: query,
    );
    final headers = {
      'X-Auth-Token': ?token,
      if (body != null) 'Content-Type': 'application/json',
    };
    try {
      final r =
          await (body == null
                  ? client.get(url, headers: headers)
                  : client.post(
                      url,
                      headers: headers,
                      body: utf8.encode(jsonEncode(body)),
                    ))
              .timeout(const Duration(seconds: 15));
      if (r.statusCode == 401) {
        throw token == null ? Failure.credentials : Failure.expired;
      }
      if (r.statusCode < 200 || r.statusCode >= 300) throw Failure.server;
      try {
        return parse(r);
      } catch (_) {
        throw Failure.server;
      }
    } on Failure {
      rethrow;
    } catch (_) {
      throw Failure.network;
    }
  }

  String decode(http.Response r) => utf8.decode(r.bodyBytes).trim();
  Future<String> login(String user, String password) => request(['login'], (r) {
    final token = decode(r);
    if (token.isEmpty) throw Failure.server;
    return token;
  }, body: {'name': user, 'pwd': password});
  Future<void> logout(String token) =>
      request(['logout'], (r) {}, token: token, body: {});
  Future<List<String>> channels(String token) => request(
    ['channels'],
    (r) => List<String>.from(jsonDecode(decode(r))).toSet().toList(),
    token: token,
  );
  Future<List<Message>> page(
    String token,
    String name,
    int before, {
    int limit = 20,
  }) => request(
    ['channel', name],
    (r) =>
        (jsonDecode(decode(r)) as List).map((e) => Message.parse(e)).toList(),
    token: token,
    query: {
      'limit': limit.toString(),
      'reverse': 'true',
      'lastKnownId': '$before',
    },
  );
  Future<int> send(String token, String user, String name, String text) =>
      request(
        ['messages'],
        (r) => int.parse(decode(r).replaceAll('"', '')),
        token: token,
        body: {
          'from': user,
          'to': name,
          'data': {
            'Text': {'text': text},
          },
        },
      );
  Future<Uint8List> picture(String token, String link, bool full) => request(
    [full ? 'img' : 'thumb', ...link.split('/')],
    (r) => r.bodyBytes,
    token: token,
  );
}
