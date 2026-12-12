import 'package:channel_chat/src/data/chat_gateway.dart';
import 'package:channel_chat/src/data/session_store.dart';
import 'package:channel_chat/src/domain/chat_exception.dart';
import 'package:channel_chat/src/presentation/chat_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('неверный пароль остаётся на экране входа', (tester) async {
    final gateway = FakeChatGateway()
      ..loginError = const ChatException(ChatErrorKind.credentials);
    await tester.pumpWidget(
      ChatApp(
        gateway: gateway,
        sessionStore: MemorySessionStore(),
        drafts: MemoryDraftStore(),
        account: MemoryAccountStore(),
        media: FakeMediaCache(),
        notifier: FakeLocalNotifier(),
        locale: const Locale('ru'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'ann');
    await tester.enterText(find.byType(TextField).at(1), 'bad');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();

    expect(find.text('Неверный логин или пароль'), findsOneWidget);
    expect(find.text('Войти'), findsOneWidget);
    expect(gateway.loginCount, 1);
  });

  testWidgets('поворот не запрашивает каналы и сообщения заново', (
    tester,
  ) async {
    final gateway = FakeChatGateway()
      ..channelList = const ['general@channel']
      ..messagesHandler = (_, _) async => MessagePage(
        messages: [message('1', 'живое сообщение')],
        hasMore: false,
      );
    final store = MemorySessionStore()
      ..saved = const StoredSession(token: 'token', user: 'ann');
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ChatApp(
        gateway: gateway,
        sessionStore: store,
        drafts: MemoryDraftStore(),
        account: MemoryAccountStore(),
        media: FakeMediaCache(),
        notifier: FakeLocalNotifier(),
        locale: const Locale('ru'),
      ),
    );
    await tester.pumpAndSettle();
    expect(gateway.channelsCount, greaterThanOrEqualTo(1));
    final channelsAfterOpen = gateway.channelsCount;

    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();
    expect(find.text('живое сообщение'), findsOneWidget);
    final messagesAfterOpen = gateway.messageCount;

    tester.view.physicalSize = const Size(900, 500);
    await tester.pump();

    expect(gateway.channelsCount, channelsAfterOpen);
    expect(gateway.messageCount, messagesAfterOpen);
    expect(find.text('живое сообщение'), findsOneWidget);
    expect(find.text('general@channel'), findsWidgets);
  });

  testWidgets('тап по уведомлению открывает канал после входа', (tester) async {
    final gateway = FakeChatGateway()
      ..channelList = const ['news@channel']
      ..messagesHandler = (_, _) async => MessagePage(
        messages: [message('1', 'из уведомления', from: 'bob')],
        hasMore: false,
      );
    final notifier = FakeLocalNotifier()..launch = 'news@channel';

    await tester.pumpWidget(
      ChatApp(
        gateway: gateway,
        sessionStore: MemorySessionStore(),
        drafts: MemoryDraftStore(),
        account: MemoryAccountStore(),
        media: FakeMediaCache(),
        notifier: notifier,
        locale: const Locale('ru'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'ann');
    await tester.enterText(find.byType(TextField).at(1), 'secret');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();

    expect(find.text('из уведомления'), findsOneWidget);
  });
}
