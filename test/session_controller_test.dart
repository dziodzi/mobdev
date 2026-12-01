import 'package:channel_chat/src/domain/chat_exception.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

import 'package:channel_chat/src/presentation/session_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'пароль не сохраняется, а повторный выход чистит данные один раз',
    () async {
      final gateway = FakeChatGateway();
      final store = MemorySessionStore();
      final drafts = MemoryDraftStore();
      final session = SessionController(
        gateway: gateway,
        store: store,
        drafts: drafts,
      );

      await session.login('ann', 'secret');
      await drafts.write('ann', '1@channel', 'черновик');
      expect(store.saved?.user, 'ann');
      expect(store.saved?.token, 'token');

      session.logout();
      session.logout();
      await Future<void>.delayed(Duration.zero);

      expect(session.user, isNull);
      expect(store.saved, isNull);
      expect(drafts.clearCount, 1);
      expect(await drafts.read('ann', '1@channel'), isNull);
      expect(gateway.logoutCount, 1);
      expect(drafts.values.values, isNot(contains('secret')));
      session.dispose();
    },
  );

  test('два 401 завершают сессию один раз', () async {
    final gateway = FakeChatGateway();
    final drafts = MemoryDraftStore();
    final session = SessionController(
      gateway: gateway,
      store: MemorySessionStore(),
      drafts: drafts,
    );
    await session.login('ann', 'secret');
    await drafts.write('bob', '1@channel', 'остаётся');

    session.endSession();
    session.endSession();
    await Future<void>.delayed(Duration.zero);

    expect(session.epoch, 1);
    expect(drafts.clearCount, 1);
    expect(await drafts.read('bob', '1@channel'), 'остаётся');
    expect(gateway.logoutCount, 0);
    session.dispose();
  });

  test('неверный пароль остаётся на входе', () async {
    final gateway = FakeChatGateway()
      ..loginError = const ChatException(ChatErrorKind.credentials);
    final session = SessionController(
      gateway: gateway,
      store: MemorySessionStore(),
      drafts: MemoryDraftStore(),
    );

    final first = session.login('ann', 'bad');
    final second = session.login('ann', 'bad');
    await Future.wait([first, second]);

    expect(session.user, isNull);
    expect(session.loginError, ChatErrorKind.credentials);
    expect(gateway.loginCount, 1);
    session.dispose();
  });
}
