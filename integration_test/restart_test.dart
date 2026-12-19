import 'dart:typed_data';

import 'package:channels/api.dart';
import 'package:channels/cache.dart';
import 'package:channels/demo.dart';
import 'package:channels/main.dart';
import 'package:channels/state.dart';
import 'package:channels/vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Cold start offline, FIFO, uncertain response and 401', (
    t,
  ) async {
    final demo = Demo()..online = false;
    final db = await LocalCache.open();
    final small = LocalCache(db.db, imageLimit: 5);
    await small.clear('eviction');
    for (final key in ['one', 'two', 'three']) {
      await small.storeImage('eviction', key, Uint8List.fromList([1, 2]));
    }
    expect(await small.image('eviction', 'one'), isNull);
    expect(await small.image('eviction', 'two'), isNotNull);
    await small.clear('eviction');
    final vault = Vault('scenarios');
    final m = ChatState(Api(demo.client), vault, db);
    Future<void> wait([int ms = 1200]) async {
      await Future<void>.delayed(Duration(milliseconds: ms));
      await t.pumpAndSettle();
    }

    await m.restore();
    expect(m.authorized, isTrue);
    expect(m.names, Demo.names);
    expect(m.room('Книги').unread, 2);
    expect(m.room('Разработка').muted, isTrue);
    expect(m.room('Разработка').draft, 'Код');
    await t.pumpWidget(Channels(m, demo: demo));
    await wait();
    m.select('Дизайн');
    final first = m.current!;
    expect(first.messages.length, 56);
    expect(first.draft, 'Ещё один черновик');
    expect(first.queue.single.status, Delivery.queued);
    await wait();
    expect(find.text('В очереди'), findsOneWidget);
    expect(await m.pictures['false:sunset.png'], isNotEmpty);
    m.select('Музыка');
    await wait();
    expect(find.textContaining('Этот чат ещё не загружен'), findsOneWidget);
    m.select('Дизайн');
    await wait();
    m.change(first, first.queue.single, 'Исправлено');
    await m.send(first);
    expect(first.queue.length, 2);
    demo.online = true;
    await m.check();
    await wait();
    expect(first.queue, isEmpty);
    expect(first.messages[57]!.text, 'Исправлено');
    expect(first.messages[58]!.text, 'Ещё один черновик');
    demo.lose = true;
    m.edit(first, 'Ответ потерян');
    await m.send(first);
    await wait();
    expect(find.text('Не удалось подтвердить отправку'), findsOneWidget);
    await t.tap(find.text('Повторить'));
    await wait();
    expect(find.textContaining('могло быть доставлено'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await wait();
    await m.load(first);
    expect(first.messages[59]!.text, 'Ответ потерян');
    m.remove(first, first.queue.single);
    expect(first.messages.length, 59);
    demo.expired = true;
    await Future.wait([m.refresh(), m.load(first)]);
    await wait();
    expect(find.text('Войти'), findsOneWidget);
    m.openFromAlert('scenarios:Миша', 'Разработка');
    await m.login('Миша', '1234');
    await wait();
    expect(m.current!.name, 'Разработка');
    expect(find.text('Код'), findsOneWidget);
    await m.logout();
    await wait();
    expect(await vault.read(), isNull);
    expect(await db.read('scenarios:Миша'), isEmpty);
    expect(await db.image('scenarios:Миша', 'false:sunset.png'), isNull);
    await m.login('Другой', '1234');
    await wait();
    expect(m.room('Разработка').draft, isEmpty);
    await m.logout();
    await wait();
  }, skip: !const bool.fromEnvironment('CHECK_RESTART'));
}
