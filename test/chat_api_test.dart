import 'dart:io';

import 'package:channel_chat/src/data/chat_api.dart';
import 'package:channel_chat/src/domain/chat_exception.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('неверный логин, обрыв и ответ сервера различаются', () async {
    final denied = ChatApi(
      client: MockClient((request) async => http.Response('Wrong', 401)),
    );
    final down = ChatApi(
      client: MockClient((request) async => http.Response('no', 503)),
    );
    final offline = ChatApi(
      client: MockClient((request) async {
        throw const SocketException('down');
      }),
    );

    expect(
      () => denied.login('ann', 'bad'),
      throwsA(
        isA<ChatException>().having(
          (error) => error.kind,
          'kind',
          ChatErrorKind.credentials,
        ),
      ),
    );
    expect(
      () => down.login('ann', 'bad'),
      throwsA(
        isA<ChatException>().having(
          (error) => error.kind,
          'kind',
          ChatErrorKind.server,
        ),
      ),
    );
    expect(
      () => offline.login('ann', 'bad'),
      throwsA(
        isA<ChatException>().having(
          (error) => error.kind,
          'kind',
          ChatErrorKind.offline,
        ),
      ),
    );
  });

  test(
    'логин читает токен, отправка читает id, 401 на сообщении отдельный',
    () async {
      final client = MockClient((request) async {
        if (request.url.path == '/login') {
          expect(request.body, contains('"pwd":"secret"'));
          return http.Response('"token-1"', 200);
        }
        if (request.url.path == '/messages') {
          return http.Response('77', 200);
        }
        if (request.url.path == '/channels') {
          return http.Response('["a@channel"]', 200);
        }
        expect(request.url.toString(), contains('limit=20'));
        expect(request.url.toString(), contains('reverse=true'));
        expect(request.url.toString(), contains('a%20b%40channel'));
        return http.Response(
          '[{"id":3,"from":"ann","data":{"Text":{"text":"hi"}}}]',
          200,
        );
      });
      final api = ChatApi(client: client);

      expect(await api.login('ann', 'secret'), 'token-1');
      expect(await api.channels('token-1'), ['a@channel']);
      final page = await api.messages('token-1', 'a b@channel');
      expect(page.hasMore, isFalse);
      expect(page.messages.single.id, '3');
      expect(await api.send('token-1', 'a@channel', 'ann', 'hi'), '77');
    },
  );

  test('битый json считается ошибкой сервера', () async {
    final api = ChatApi(
      client: MockClient((request) async => http.Response('{', 200)),
    );

    expect(
      () => api.channels('token'),
      throwsA(
        isA<ChatException>().having(
          (error) => error.kind,
          'kind',
          ChatErrorKind.server,
        ),
      ),
    );
  });

  test('401 защищённого запроса не путается с неверным паролем', () async {
    final api = ChatApi(
      client: MockClient((request) async => http.Response('no', 401)),
    );

    expect(
      () => api.channels('expired'),
      throwsA(
        isA<ChatException>().having(
          (error) => error.kind,
          'kind',
          ChatErrorKind.unauthorized,
        ),
      ),
    );
  });
}
