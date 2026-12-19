import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab4/app.dart';
import 'package:lab4/data/models/chat_message.dart';
import 'package:lab4/data/storage/auth_storage.dart';
import 'package:lab4/data/storage/draft_storage.dart';
import 'package:lab4/data/storage/image_cache_store.dart';
import 'package:lab4/data/storage/notification_store.dart';
import 'package:lab4/data/storage/outgoing_storage.dart';
import 'package:lab4/data/api/image_downloader.dart';
import 'package:lab4/state/session.dart';
import 'package:lab4/state/workspace.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

ProviderContainer _appContainer(
  FakeChatApi api, {
  AuthStorage? auth,
  DraftStorage? drafts,
  FakeChatNotifier? notifier,
  ImageDownloader? downloader,
  NotificationStore? notificationStore,
  OutgoingStorage? outgoing,
}) {
  final container = ProviderContainer(
    overrides: [
      authStorageProvider.overrideWithValue(auth ?? _MemoryAuth()),
      chatApiProvider.overrideWithValue(api),
      draftStorageProvider.overrideWithValue(drafts ?? MemoryDraftStorage()),
      outgoingStorageProvider.overrideWithValue(
        outgoing ?? MemoryOutgoingStorage(),
      ),
      notificationStoreProvider.overrideWithValue(
        notificationStore ?? MemoryNotificationStore(),
      ),
      messageCacheProvider.overrideWithValue(MemoryMessageCacheStore()),
      imageCacheProvider.overrideWithValue(MemoryImageCacheStore()),
      chatNotifierProvider.overrideWithValue(notifier ?? FakeChatNotifier()),
      imageDownloaderProvider.overrideWithValue(
        downloader ?? FakeImageDownloader(),
      ),
      socketFactoryProvider.overrideWithValue(NullSocket.new),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pumpApp(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const ChatApp()),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('вход: неверный пароль, затем успешный; чаты загружаются', (tester) async {
    final api = FakeChatApi();
    api.loginHandler = (name, password) async {
      if (password != 'good') throw unauthorized;
      return 'token-$name';
    };
    api.channelsHandler = () async => ['1@channel', 'general@channel'];
    final container = _appContainer(api);
    await _pumpApp(tester, container);

    expect(find.text('Вход'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'alice');
    await tester.enterText(find.byType(TextField).at(1), 'bad');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Неверный логин или пароль'), findsOneWidget);
    expect(find.text('Вход'), findsOneWidget);

    // Пароль скрыт по умолчанию.
    final passwordField = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(passwordField.obscureText, isTrue);

    await tester.enterText(find.byType(TextField).at(1), 'good');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();

    expect(find.text('1@channel'), findsOneWidget);
    expect(find.text('general@channel'), findsOneWidget);
    expect(api.lastLoginPassword, 'good');
  });

  testWidgets('ошибки входа: сеть и сервер различаются', (tester) async {
    final api = FakeChatApi();
    final container = _appContainer(api);
    await _pumpApp(tester, container);

    await tester.enterText(find.byType(TextField).at(0), 'alice');
    await tester.enterText(find.byType(TextField).at(1), 'pw');

    api.loginHandler = (_, _) async => throw network;
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось связаться с сервером'), findsOneWidget);

    api.loginHandler = (_, _) async => throw server;
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Сервис временно недоступен'), findsOneWidget);
  });

  testWidgets('повторное нажатие во время входа не отправляет второй запрос', (tester) async {
    final api = FakeChatApi();
    final completer = Completer<String>();
    var logins = 0;
    api.loginHandler = (_, _) {
      logins++;
      return completer.future;
    };
    final container = _appContainer(api);
    await _pumpApp(tester, container);

    await tester.enterText(find.byType(TextField).at(0), 'alice');
    await tester.enterText(find.byType(TextField).at(1), 'pw');
    await tester.tap(find.text('Войти'));
    await tester.pump();
    // Во время загрузки виден индикатор, кнопка неактивна.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(logins, 1);
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    await tester.pump();
    expect(logins, 1);
    completer.complete('tok');
    await tester.pumpAndSettle();
    expect(find.text('Вход'), findsNothing);
  });

  testWidgets('открытие чата, назад к списку, ландшафт', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add(
      (_, _, _) async => HistoryPage(
        messages: [msg(1, 'привет'), msg(2, 'как дела')],
        hasMore: true,
      ),
    );
    final container = _appContainer(api, auth: _MemoryAuth(initial: const Credentials(username: 'alice', token: 't')));
    await _pumpApp(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();
    expect(find.text('привет'), findsOneWidget);
    expect(find.text('как дела'), findsOneWidget);

    // Поворот: запросов сообщений не добавилось.
    final requestsBefore = api.calls.where((c) => c.startsWith('messages:')).length;
    tester.view.physicalSize = const Size(900, 400);
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('messages:')).length, requestsBefore);
    // В ландшафте слева список, справа чат.
    expect(find.text('general@channel'), findsWidgets);
    expect(find.text('привет'), findsOneWidget);

    // Назад в портрете — к списку чатов.
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('К списку чатов'));
    await tester.pumpAndSettle();
    expect(find.text('привет'), findsNothing);
    expect(find.text('general@channel'), findsOneWidget);
  });

  testWidgets('пустое сообщение не отправляется; черновик сохраняется при повороте', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add((_, _, _) async => const HistoryPage(messages: [], hasMore: false));
    final container = _appContainer(api, auth: _MemoryAuth(initial: const Credentials(username: 'alice', token: 't')));
    await _pumpApp(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();

    final input = find.byType(TextField);
    await tester.enterText(input, '   \n ');
    await tester.tap(find.byTooltip('Отправить'));
    await tester.pumpAndSettle();
    expect(api.sentTexts, isEmpty);

    await tester.enterText(input, 'черновик для general');
    await tester.pump();
    tester.view.physicalSize = const Size(900, 400);
    await tester.pumpAndSettle();
    // Поле ввода восстановило текст черновика после поворота.
    expect(find.text('черновик для general'), findsWidgets);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'черновик для general',
    );
    expect(container.read(workspaceProvider).drafts['general@channel'], 'черновик для general');

    // Отправка после поворота.
    await tester.tap(find.byTooltip('Отправить'));
    await tester.pumpAndSettle();
    expect(api.sentTexts, ['черновик для general']);
  });

  testWidgets('неудачная отправка: статус, предупреждение при повторе, возврат в редактор', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add((_, _, _) async => const HistoryPage(messages: [], hasMore: false));
    api.sendHandler = (_, _, _) async => throw indeterminate;
    final container = _appContainer(api, auth: MemoryAuth(initial: const Credentials(username: 'alice', token: 't')));
    await _pumpApp(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'доставлено?');
    await tester.pump();
    await tester.tap(find.byTooltip('Отправить'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось подтвердить отправку'), findsOneWidget);
    expect(api.sentTexts.length, 1);

    // Автоматического повтора нет.
    await tester.pump(const Duration(seconds: 5));
    expect(api.sentTexts.length, 1);

    // Повтор требует подтверждения с предупреждением.
    api.sendHandler = (_, _, _) async => 900;
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.textContaining('мог принять сообщение'), findsOneWidget);
    await tester.tap(find.text('Отправить ещё раз'));
    await tester.pumpAndSettle();
    expect(api.sentTexts.length, 2);
    // Подтверждённое сообщение появляется в обычной истории (без
    // локального статуса «Отправлено»).
    expect(find.text('доставлено?'), findsOneWidget);
    expect(find.text('Не удалось подтвердить отправку'), findsNothing);
    expect(find.text('Отправлено'), findsNothing);

    // Нет связи: сообщение остаётся в очереди («В очереди»), его можно
    // изменить или отменить, пока отправка не началась.
    api.sendHandler = (_, _, _) async => throw network;
    await tester.enterText(find.byType(TextField), 'вернись');
    await tester.pump();
    await tester.tap(find.byTooltip('Отправить'));
    await tester.pumpAndSettle();
    expect(find.text('В очереди'), findsOneWidget);
    expect(find.text('Изменить'), findsOneWidget);
    // Отмена убирает сообщение из очереди (на сервере его нет).
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(find.text('вернись'), findsNothing);
    expect(find.text('В очереди'), findsNothing);
  });

  testWidgets('картинка открывается на весь экран и закрывается', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add(
      (_, _, _) async => HistoryPage(
        messages: [
          ChatMessage(
            id: 1,
            from: 'bob',
            to: 'general@channel',
            time: DateTime.fromMillisecondsSinceEpoch(1700000000000),
            imageLink: 'bob/pic.png',
          ),
        ],
        hasMore: false,
      ),
    );
    final container = _appContainer(api, auth: MemoryAuth(initial: const Credentials(username: 'alice', token: 't')));
    await _pumpApp(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();
    // Миниатюра из локального кэша (в тесте сеть недоступна, но клик
    // обрабатывается).
    await tester.tap(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == 'CachedThumbImage'),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Закрыть'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Закрыть'), findsNothing);
    // Вернулись в тот же чат.
    expect(find.text('general@channel'), findsOneWidget);
    expect(find.byTooltip('К списку чатов'), findsOneWidget);
  });

  testWidgets('создание чата из списка каналов', (tester) async {
    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    final container = _appContainer(api, auth: MemoryAuth(initial: const Credentials(username: 'alice', token: 't')));
    await _pumpApp(tester, container);

    await tester.tap(find.byTooltip('Создать чат'));
    await tester.pumpAndSettle();
    expect(find.text('Новый чат'), findsOneWidget);

    // Недопустимое имя — ошибка в диалоге, запроса нет.
    await tester.enterText(find.byType(TextField), 'плохое имя');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(
      find.text('Недопустимое название: буквы, цифры, _ и -, без пробелов'),
      findsOneWidget,
    );
    expect(api.sentTexts, isEmpty);

    api.channelsHandler = () async => ['general@channel', 'my_chat@channel'];
    await tester.enterText(find.byType(TextField), 'my_chat');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(api.sentTexts, ['Канал создан']);
    expect(find.text('my_chat@channel'), findsOneWidget);
    expect(find.text('Новый чат'), findsNothing);
  });

  testWidgets('выход возвращает на экран входа', (tester) async {
    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    final auth = _MemoryAuth(initial: const Credentials(username: 'alice', token: 't'));
    final container = _appContainer(api, auth: auth);
    await _pumpApp(tester, container);
    await tester.tap(find.byTooltip('Выйти'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выйти').last);
    await tester.pumpAndSettle();
    expect(find.text('Вход'), findsOneWidget);
    expect(await auth.read(), isNull);
  });
}

class _MemoryAuth implements AuthStorage {
  _MemoryAuth({this.initial});

  Credentials? initial;

  @override
  Future<Credentials?> read() async => initial;

  @override
  Future<void> save(Credentials credentials) async => initial = credentials;

  @override
  Future<void> clear() async => initial = null;
}
