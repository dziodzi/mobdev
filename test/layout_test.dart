import 'package:channels/api.dart';
import 'package:channels/main.dart';
import 'package:channels/state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'state_test.dart' show Memory;

void main() {
  testWidgets('Landscape keyboard, large text and back navigation', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(844, 390);
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(() {
      t.view.reset();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final m = ChatState(
      Api(
        MockClient(
          (request) async => Response(switch (request.url.path) {
            '/login' => 'token',
            '/channels' => '["test"]',
            _ => '[]',
          }, 200),
        ),
      ),
      Memory(),
    );
    await m.login('A', 'test');
    await t.pumpWidget(Channels(m));
    await t.pumpAndSettle();
    expect(find.text('Выберите чат'), findsOneWidget);
    await t.tap(find.text('test'));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 250);
    await t.enterText(find.byType(TextField), 'line\n' * 50);
    await t.pumpAndSettle();
    expect(t.getBottomRight(find.byTooltip('Отправить')).dy, lessThan(141));
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(m.current, isNull);
    expect(m.authorized, isTrue);
  });
}
