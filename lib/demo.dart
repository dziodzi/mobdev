import 'dart:convert';
import 'dart:ui' as ui;

import 'package:http/http.dart';
import 'package:http/testing.dart';

/// In-memory HTTP fixture. Never forwards requests to the public server.
class Demo {
  bool online = true, expired = false, lose = false;
  int requests = 0;
  final posts = <Map<String, dynamic>>[];
  static const names = [
    'Дизайн',
    'Разработка',
    'Общее',
    'Музыка',
    'Путешествия',
    'Книги',
  ];
  late final client = MockClient(handle);
  Future<Response> handle(Request request) async {
    requests++;
    final url = request.url;
    await Future<void>.delayed(
      Duration(milliseconds: url.pathSegments.last == names[1] ? 900 : 350),
    );
    if (!online) throw ClientException('offline');
    Response ok(Object value) => Response.bytes(
      utf8.encode(value is String ? value : jsonEncode(value)),
      200,
    );
    switch (url.pathSegments.first) {
      case 'login':
        if (jsonDecode(utf8.decode(request.bodyBytes))['pwd'] != '1234') {
          return Response('', 401);
        }
        expired = false;
        return ok('demo');
      case 'logout':
        return ok('');
      case 'channels':
        return expired ? Response('', 401) : ok(names);
    }
    if (expired) return Response('', 401);
    switch (url.pathSegments.first) {
      case 'channel':
        final before = int.parse(url.queryParameters['lastKnownId']!);
        final name = url.pathSegments.last;
        return ok(
          [
            ...posts.reversed.where((p) => p['to'] == name),
            for (int i = 56; i > 0; i--)
              {
                'id': i,
                'from': i.isEven ? 'Саша' : 'Анна',
                'data': i == 55
                    ? {
                        'Image': {'link': 'sunset.png'},
                      }
                    : {
                        'Text': {
                          'text': switch (i) {
                            56 => 'Отлично! Берём этот вариант.',
                            54 => 'Как вам новая обложка?',
                            53 =>
                              'Давайте посмотрим на цвета в крупном размере.',
                            _ => '$name · $i',
                          },
                        },
                      },
              },
          ].where((p) => (p['id'] as int) < before).take(20).toList(),
        );
      case 'messages':
        posts.add({
          ...jsonDecode(utf8.decode(request.bodyBytes)),
          'id': 57 + posts.length,
        });
        if (lose) {
          lose = false;
          throw ClientException('lost');
        }
        return ok(56 + posts.length);
      default:
        final recorder = ui.PictureRecorder();
        final c = ui.Canvas(recorder);
        c.drawPaint(
          ui.Paint()
            ..shader = ui.Gradient.linear(
              ui.Offset.zero,
              const ui.Offset(0, 600),
              const [ui.Color(0xff5655b9), ui.Color(0xffffad88)],
            ),
        );
        c.drawCircle(
          const ui.Offset(550, 268),
          112,
          ui.Paint()..color = const ui.Color(0xffffe7ad),
        );
        for (int i = 0; i < 3; i++) {
          c.drawCircle(
            ui.Offset(i.isEven ? 130 : 750, 870 + i * 90),
            560,
            ui.Paint()
              ..color = [
                const ui.Color(0xff7162ad),
                const ui.Color(0xff443780),
                const ui.Color(0xff261e55),
              ][i],
          );
        }
        final image = await recorder.endRecording().toImage(900, 600);
        return Response.bytes(
          (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
              .asUint8List(),
          200,
        );
    }
  }
}
