import 'package:channel_chat/src/domain/chat_exception.dart';
import 'package:channel_chat/src/presentation/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'пароль не сохраняется, а повторный выход чистит данные один раз',
    () async {
      final gateway = FakeChatGateway();
      final store = MemorySessionStore();
      final drafts = MemoryDraftStore();
      final account = MemoryAccountStore();
      final media = FakeMediaCache();
      final notifier = FakeLocalNotifier();
      final session = SessionController(
        gateway: gateway,
        store: store,
        drafts: drafts,
        account: account,
        media: media,
        notifier: notifier,
      );

      await session.login('ann', 'secret');
      await drafts.write('ann', '1@channel', 'черновик');
      await account.writeChannels('ann', const ['1@channel']);
      expect(store.saved?.user, 'ann');
      expect(store.saved?.token, 'token');

      session.logout();
      session.logout();
      await Future<void>.delayed(Duration.zero);

      expect(session.user, isNull);
      expect(store.saved, isNull);
      expect(drafts.clearCount, 1);
      expect(account.clearCount, 1);
      expect(media.clearCount, 1);
      expect(notifier.cancelCount, 1);
      expect(await drafts.read('ann', '1@channel'), isNull);
      expect(gateway.logoutCount, 1);
      expect(drafts.values.values, isNot(contains('secret')));
      session.dispose();
    },
  );

  test('два 401 завершают сессию один раз и не чистят кэш', () async {
    final gateway = FakeChatGateway();
    final drafts = MemoryDraftStore();
    final account = MemoryAccountStore();
    final session = SessionController(
      gateway: gateway,
      store: MemorySessionStore(),
      drafts: drafts,
      account: account,
      media: FakeMediaCache(),
      notifier: FakeLocalNotifier(),
    );
    await session.login('ann', 'secret');
    await drafts.write('bob', '1@channel', 'остаётся');
    await account.writeChannels('ann', const ['1@channel']);

    session.endSession();
    session.endSession();
    await Future<void>.delayed(Duration.zero);

    expect(session.epoch, 1);
    expect(drafts.clearCount, 1);
    expect(account.clearCount, 0);
    expect(await account.readChannels('ann'), ['1@channel']);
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
      account: MemoryAccountStore(),
      media: FakeMediaCache(),
      notifier: FakeLocalNotifier(),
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
