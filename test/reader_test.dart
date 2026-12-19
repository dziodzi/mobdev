import 'dart:convert';

import 'package:channels/api.dart';
import 'package:channels/main.dart';
import 'package:channels/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

void main() {
  testWidgets('Reader keeps position until the new messages button is tapped', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    int top = 20;
    final m = ChatState(
      Api(
        MockClient((request) async {
          if (request.url.path == '/login') return Response('token', 200);
          if (request.url.path == '/channels') return Response('[]', 200);
          return Response(
            jsonEncode([
              for (int i = top; i > top - 20; i--)
                {
                  'id': i,
                  'from': 'B',
                  'data': {
                    'Text': {'text': 'Message $i'},
                  },
                },
            ]),
            200,
          );
        }),
      ),
      Memory(),
      Store(),
      alerts: Inbox(),
    );
    await m.login('A', 'test');
    m.select('a');
    await t.pumpWidget(Channels(m));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, 420));
    await t.pumpAndSettle();
    final r = m.current!;
    expect(r.offset, greaterThan(100));
    final before = r.offset;
    top = 22;
    await m.load(r);
    await t.pumpAndSettle();
    expect(r.offset, before);
    expect(r.unread, 2);
    await t.tap(find.text('Новые сообщения · 2'));
    await t.pumpAndSettle();
    expect(r.unread, 0);
    expect(r.offset, 0);
    expect(find.text('Message 22'), findsOneWidget);
  });
}
