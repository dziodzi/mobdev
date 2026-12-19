import 'dart:async';
import 'dart:convert';

import 'package:channels/api.dart';
import 'package:channels/state.dart';
import 'package:channels/vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

class Memory extends Vault {
  Memory() : super('test');
  Map<String, dynamic>? value;
  @override
  Future<void> write(Map<String, dynamic>? data) async {
    value = data;
  }

  @override
  Future<Map<String, dynamic>?> read() async => value;
}

void main() {
  late ChatState m;
  late Memory vault;
  late Future<Response> Function(Request) handler;
  late Room r;
  setUp(() async {
    vault = Memory();
    handler = (req) async => Response('[]', 200);
    m = ChatState(
      Api(
        MockClient(
          (req) async =>
              req.url.path == '/login' ? Response('ok', 200) : handler(req),
        ),
      ),
      vault,
    );
    await m.login('A', 'test');
    m.select('a');
    r = m.current!;
    await Future<void>.delayed(Duration.zero);
  });
  test('Reject blanks and double taps, preserve later edits', () async {
    int calls = 0;
    final result = Completer<Response>();
    handler = (req) {
      calls++;
      return result.future;
    };
    m.edit(r, ' \n ');
    await m.send(r);
    expect(calls, 0);
    m.edit(r, 'first');
    final sent = m.send(r);
    await m.send(r);
    m.edit(r, 'second');
    result.complete(Response('42', 200));
    await sent;
    expect(calls, 1);
    expect(r.messages[42]!.text, 'first');
    expect(r.draft, 'second');
  });
  test('Uncertain send survives restart without reposting', () async {
    int calls = 0;
    handler = (req) async {
      if (req.method == 'POST') {
        calls++;
        throw ClientException('lost');
      }
      return Response('[]', 200);
    };
    m.edit(r, 'text');
    await m.send(r);
    await m.refresh();
    final restored = ChatState(m.api, vault);
    await restored.restore();
    final room = restored.rooms['a']!;
    expect(room.pending, 'text');
    expect(room.sending, isFalse);
    expect(calls, 1);
    restored.edit(room, 'new');
    restored.recover(room);
    expect(room.draft, 'text\nnew');
    expect(room.pending, isNull);
  });
  test('Older pages preserve messages on 503 and merge by id', () async {
    final urls = <Uri>[];
    handler = (req) async {
      urls.add(req.url);
      if (urls.length == 2) return Response('', 503);
      return Response(
        jsonEncode([
          for (int i = 30; i > 10; i--)
            {
              'id': '$i',
              'from': 'A',
              'data': {
                'Text': {'text': 'ok'},
              },
            },
        ]),
        200,
      );
    };
    await m.load(r);
    await m.load(r, older: true);
    expect(r.error, Failure.server);
    expect(r.messages.length, 20);
    await m.load(r, older: true);
    expect(urls.last.queryParameters, {
      'reverse': 'true',
      'limit': '20',
      'lastKnownId': '11',
    });
    expect(r.messages.length, 20);
  });
  test('Late request cannot repopulate state after logout', () async {
    final result = Completer<Response>();
    handler = (_) => result.future;
    final future = m.refresh();
    m.edit(r, 'private');
    m.logout();
    result.complete(Response('["old"]', 200));
    await future;
    expect(m.names, isEmpty);
    expect(m.rooms, isEmpty);
    expect(vault.value, isNull);
  });
}
