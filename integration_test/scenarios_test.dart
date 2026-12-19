import 'package:channels/api.dart';
import 'package:channels/cache.dart';
import 'package:channels/demo.dart';
import 'package:channels/main.dart';
import 'package:channels/state.dart';
import 'package:channels/vault.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Channels on iPhone', (t) async {
    final demo = Demo(), vault = Vault('scenarios');
    await vault.write(null);
    final db = await LocalCache.open();
    await db.clear('scenarios:Миша');
    final m = ChatState(Api(demo.client), vault, db);
    Future<void> wait([int ms = 900]) async {
      await Future<void>.delayed(Duration(milliseconds: ms));
      await t.pumpAndSettle();
    }

    Future<void> rotate(DeviceOrientation orientation) async {
      final count = demo.requests;
      await SystemChrome.setPreferredOrientations([orientation]);
      await wait(1200);
      expect(demo.requests, count);
      expect(
        t.view.physicalSize.width > t.view.physicalSize.height,
        orientation == DeviceOrientation.landscapeLeft,
      );
    }

    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await t.pumpWidget(Channels(m, demo: demo));
    await wait();
    final fields = find.byType(TextField);
    await t.enterText(fields.first, 'Миша');
    await t.enterText(fields.last, 'wrong');
    await t.pump();
    await t.tap(find.text('Войти'));
    await wait();
    expect(find.text('Неверный логин или пароль'), findsOneWidget);
    await t.enterText(fields.last, '1234');
    await t.pump();
    await t.tap(find.text('Войти'));
    await wait(3000);
    await t.tap(find.text('Дизайн'));
    await wait(1500);
    final first = m.current!;
    expect(first.messages.length, 20);
    await m.load(first, older: true);
    await m.load(first, older: true);
    expect(first.messages.length, 56);
    await wait();
    await t.tap(find.byType(Image).first);
    await wait();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await wait(1500);
    await rotate(DeviceOrientation.landscapeLeft);
    await wait(1600);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    final image = find.descendant(
      of: find.byType(InteractiveViewer),
      matching: find.byType(RawImage),
    );
    expect(t.widget<RawImage>(image).image, isNotNull);
    expect(t.getSize(image).width, greaterThan(300));
    expect(t.getSize(image).height, greaterThan(200));

    await t.tap(find.byTooltip('Закрыть'));
    await wait();
    expect(m.current, first);
    expect(find.text('Разработка'), findsOneWidget);
    await wait(1600);
    m.edit(first, 'Эскиз');
    await rotate(DeviceOrientation.portraitUp);
    expect(find.text('Эскиз'), findsOneWidget);
    m.select('Разработка');
    final second = m.current!;
    m.edit(second, 'Код');
    m.select('Дизайн');
    await wait(1400);
    expect(m.current, first);
    expect(second.messages.length, 20);
    m.mute(second);
    await demo.receive('Книги', ['a', 'b']);
    await m.load(m.room('Книги'), probe: true);
    expect(m.room('Книги').unread, 2);
    demo.online = false;
    await m.check();
    await t.tap(find.byTooltip('Отправить'));
    await wait(1400);
    expect(find.text('В очереди'), findsOneWidget);
    expect(first.queue.single.text, 'Эскиз');
    m.edit(first, 'Ещё один черновик');
    await m.save();
    if (const bool.fromEnvironment('SEED_RESTART')) {
      await SystemChrome.setPreferredOrientations([]);
      return;
    }
    await m.logout();
    await wait();
  });
}
