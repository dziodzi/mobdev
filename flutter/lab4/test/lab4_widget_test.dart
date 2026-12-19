import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab4/app.dart';
import 'package:lab4/data/models/cached_chat.dart';
import 'package:lab4/data/models/chat_message.dart';
import 'package:lab4/data/storage/auth_storage.dart';
import 'package:lab4/data/storage/draft_storage.dart';
import 'package:lab4/data/storage/image_cache_store.dart';
import 'package:lab4/data/storage/notification_store.dart';
import 'package:lab4/data/storage/outgoing_storage.dart';
import 'package:lab4/state/notification_payload.dart';
import 'package:lab4/state/session.dart';
import 'package:lab4/state/workspace.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

ProviderContainer _container(
  FakeChatApi api, {
  AuthStorage? auth,
  MemoryMessageCacheStore? cache,
  MemoryImageCacheStore? imageCache,
  MemoryNotificationStore? notifications,
  MemoryOutgoingStorage? outgoing,
  FakeChatNotifier? notifier,
  FakeImageDownloader? downloader,
}) {
  final container = ProviderContainer(
    overrides: [
      authStorageProvider.overrideWithValue(
        auth ?? MemoryAuth(initial: const Credentials(username: 'alice', token: 't')),
      ),
      chatApiProvider.overrideWithValue(api),
      draftStorageProvider.overrideWithValue(MemoryDraftStorage()),
      outgoingStorageProvider.overrideWithValue(outgoing ?? MemoryOutgoingStorage()),
      notificationStoreProvider.overrideWithValue(notifications ?? MemoryNotificationStore()),
      messageCacheProvider.overrideWithValue(cache ?? MemoryMessageCacheStore()),
      imageCacheProvider.overrideWithValue(imageCache ?? MemoryImageCacheStore()),
      chatNotifierProvider.overrideWithValue(notifier ?? FakeChatNotifier()),
      imageDownloaderProvider.overrideWithValue(downloader ?? FakeImageDownloader()),
      socketFactoryProvider.overrideWithValue(NullSocket.new),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const ChatApp()),
  );
  await tester.pumpAndSettle();
}

/// Страница истории с сообщениями от собеседника (не собственные), чтобы они
/// считались новыми при проверке сервера.
Future<HistoryPage> Function(String, int?, int) _incoming(
  List<int> ids, {
  String from = 'bob',
}) =>
    (_, _, _) async => HistoryPage(
          messages: [for (final id in ids) msg(id, 'm$id', from: from)],
          hasMore: false,
        );

void main() {
  setUp(() {});

  testWidgets('без сети: показаны сохранённые каналы и переписка, есть пометка', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final cache = MemoryMessageCacheStore();
    await cache.saveChannels('alice', ['general@channel']);
    await cache.saveChat(
      'alice',
      CachedChat(
        chat: 'general@channel',
        messages: [msg(1, 'из кэша'), msg(2, 'второе')],
        hasMore: false,
      ),
    );
    final api = FakeChatApi();
    api.channelsHandler = () async => throw network;
    api.messageHandlers
      ..add((_, _, _) async => throw network)
      ..add((_, _, _) async => throw network);
    final container = _container(api, cache: cache);
    await _pump(tester, container);

    // Каналы из кэша видны без сети.
    expect(find.text('general@channel'), findsOneWidget);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();
    // Переписка из кэша показана, с пометкой об офлайн-режиме и повтором.
    expect(find.text('из кэша'), findsOneWidget);
    expect(find.text('Нет соединения: показаны сохранённые сообщения'), findsOneWidget);
    expect(find.text('Повторить'), findsWidgets);
  });

  testWidgets('канал ещё не загружался и нет сети — «Этот чат ещё не загружен»', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    // Фоновая синхронизация после loadChannels + открытие чата.
    api.messageHandlers
      ..add((_, _, _) async => throw network)
      ..add((_, _, _) async => throw network);
    final container = _container(api);
    await _pump(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();
    expect(find.text('Этот чат ещё не загружен'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
  });

  testWidgets('счётчик непрочитанных и кнопка тихого режима в списке каналов', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final notifications = MemoryNotificationStore();
    await notifications.save('alice', {
      'b@channel': const ChannelNotificationState(unread: 3, synced: true, lastNotifiedId: 10),
    });
    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel', 'b@channel'];
    // Базовая синхронизация: оба уже synced (b — из хранилища), general пуст.
    api.messageHandlers
      ..add((_, _, _) async => pageOf([1]))
      ..add((_, _, _) async => pageOf([1, 9, 10]));
    final container = _container(api, notifications: notifications);
    await _pump(tester, container);
    expect(find.text('3'), findsOneWidget); // бейдж непрочитанных
    expect(find.byIcon(Icons.notifications_off_outlined), findsNothing);
    // Отключаем уведомления канала кнопкой.
    await tester.tap(find.byTooltip('Отключить уведомления канала').last);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    // Счётчик непрочитанного продолжает работать.
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('отказ в разрешении на уведомления: подсказка в списке, чат работает', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['b@channel'];
    api.messageHandlers.add((_, _, _) async => pageOf([1, 2]));
    final notifier = FakeChatNotifier(permissionGranted: false);
    final container = _container(api, notifier: notifier);
    await _pump(tester, container);

    expect(notifier.permissionAsked, isTrue);
    expect(
      find.text('Уведомления отключены: счётчики непрочитанного продолжают работать'),
      findsOneWidget,
    );
    // Чат продолжает работать, несмотря на отказ.
    await tester.tap(find.text('b@channel'));
    await tester.pumpAndSettle();
    expect(find.text('m2'), findsOneWidget);
  });

  testWidgets('переход из уведомления после входа в тот же аккаунт', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel', 'b@channel'];
    api.messageHandlers
      ..add((_, _, _) async => pageOf([1]))
      ..add((_, _, _) async => pageOf([2]))
      ..add((_, _, _) async => pageOf([3]));
    final auth = MemoryAuth(); // сессия истекла/не авторизован
    final notifier = FakeChatNotifier();
    final container = _container(api, auth: auth, notifier: notifier);
    await _pump(tester, container);
    expect(find.text('Вход'), findsOneWidget);

    // Нажатие на уведомление, пока показан вход.
    notifier.tap(buildNotificationPayload('alice', 'b@channel'));
    await tester.pumpAndSettle();
    expect(find.text('Вход'), findsOneWidget);

    // Входим в тот же аккаунт — сразу открывается нужный канал.
    await tester.enterText(find.byType(TextField).at(0), 'alice');
    await tester.enterText(find.byType(TextField).at(1), 'pw');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('b@channel'), findsWidgets);
    expect(find.byTooltip('К списку чатов'), findsOneWidget);
    expect(container.read(workspaceProvider).selectedChat, 'b@channel');
  });

  testWidgets('очередь без сети: «В очереди», изменение и отмена', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers
      ..add((_, _, _) async => pageOf([])) // фоновая синхронизация
      ..add((_, _, _) async => pageOf([])); // открытие чата
    api.sendHandler = (_, _, _) async => throw network;
    final container = _container(api);
    await _pump(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'позже');
    await tester.pump();
    await tester.tap(find.byTooltip('Отправить'));
    await tester.pumpAndSettle();
    expect(find.text('позже'), findsOneWidget);
    expect(find.text('В очереди'), findsOneWidget);

    // Изменение: пока отправка не началась, сообщение можно поменять.
    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'позже (испр.)');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('позже (испр.)'), findsOneWidget);
    expect(find.text('В очереди'), findsOneWidget);

    // Отмена убирает из очереди.
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(find.text('позже (испр.)'), findsNothing);
    expect(find.text('В очереди'), findsNothing);
  });

  testWidgets('кнопка «Новые сообщения» при чтении старой истории', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final cache = MemoryMessageCacheStore();
    await cache.saveChannels('alice', ['general@channel']);
    await cache.saveChat(
      'alice',
      CachedChat(
        chat: 'general@channel',
        messages: [for (var i = 1; i <= 25; i++) msg(i, 'msg $i')],
        hasMore: false,
      ),
    );
    final notifications = MemoryNotificationStore();
    await notifications.save('alice', {
      'general@channel': const ChannelNotificationState(synced: true, lastNotifiedId: 25),
    });
    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add((_, _, _) async => pageOf([25]));
    final container = _container(api, cache: cache, notifications: notifications);
    await _pump(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();

    // Пользователь отчитывает старую историю (прокрутил вверх от конца).
    final list = find.byType(ListView);
    await tester.drag(list, const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(container.read(workspaceProvider.notifier).isAtBottom('general@channel'), isFalse);

    // Пришло новое сообщение.
    final ws = container.read(workspaceProvider.notifier);
    ws.onNewMessage(msg(26, 'свежее', from: 'bob', to: 'general@channel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Новые сообщения'), findsOneWidget);
    expect(container.read(workspaceProvider).chats['general@channel']!.bufferedNew, 1);
    // Счётчик непрочитанного вырос (чат открыт, но не в конце).
    expect(ws.unreadOf('general@channel'), 1);

    // Кнопка ведёт к концу списка, буфер и счётчик сбрасываются.
    await tester.tap(find.textContaining('Новые сообщения'));
    await tester.pumpAndSettle();
    expect(find.text('свежее'), findsOneWidget);
    expect(find.textContaining('Новые сообщения'), findsNothing);
    expect(ws.unreadOf('general@channel'), 0);
  });

  testWidgets('полноразмерной картинки нет и нет сети: объяснение и миниатюра из кэша', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final imageCache = MemoryImageCacheStore();
    await imageCache.saveThumb('alice', 'bob/pic.png', kTinyPng);
    final downloader = FakeImageDownloader()..error = network;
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
    final container = _container(api, imageCache: imageCache, downloader: downloader);
    await _pump(tester, container);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();

    // Миниатюра показана из кэша (без сети).
    expect(find.byType(Image), findsWidgets);
    await tester.tap(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == 'CachedThumbImage'),
    );
    await tester.pumpAndSettle();
    // Полной картинки нет: объясняем, что нужен интернет, и показываем
    // миниатюру.
    expect(find.text('Для загрузки изображения нужен интернет'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
    expect(find.byTooltip('Закрыть'), findsOneWidget);
  });

  testWidgets('уведомление при проверке: нажатие открывает канал', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel', 'b@channel'];
    api.messageHandlers
      ..add((_, _, _) async => pageOf([1]))
      ..add((_, _, _) async => pageOf([1]));
    final notifier = FakeChatNotifier();
    final container = _container(api, notifier: notifier);
    await _pump(tester, container);

    // Проверка сервера: в b@channel новое сообщение (каналы проверяются
    // по алфавиту: b@channel, general@channel).
    api.messageHandlers
      ..add(_incoming([1, 2]))
      ..add(_incoming([1]));
    await container.read(workspaceProvider.notifier).pollOnce();
    await tester.pumpAndSettle();
    expect(notifier.shown.length, 1);
    expect(find.text('1'), findsOneWidget); // бейдж непрочитанного

    // Нажатие на уведомление открывает канал.
    notifier.tap(notifier.shown.single.payload);
    await tester.pumpAndSettle();
    expect(container.read(workspaceProvider).selectedChat, 'b@channel');
    expect(find.text('2'), findsNothing); // бейдж сброшен после прочтения
  });

  testWidgets('повторная загрузка тех же сообщений не создаёт новых уведомлений', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel', 'b@channel'];
    api.messageHandlers
      ..add((_, _, _) async => pageOf([1]))
      ..add((_, _, _) async => pageOf([1]));
    final notifier = FakeChatNotifier();
    final container = _container(api, notifier: notifier);
    await _pump(tester, container);
    final ws = container.read(workspaceProvider.notifier);

    api.messageHandlers
      ..add(_incoming([1]))
      ..add(_incoming([1, 2]));
    await ws.pollOnce();
    await tester.pumpAndSettle();
    expect(notifier.shown.length, 1);

    // Следующая проверка отдаёт те же сообщения — уведомлений больше нет.
    api.messageHandlers
      ..add(_incoming([1]))
      ..add(_incoming([1, 2]));
    await ws.pollOnce();
    await tester.pumpAndSettle();
    expect(notifier.shown.length, 1);
  });

  testWidgets('401: показываем вход и не показываем кэш до повторного входа', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final cache = MemoryMessageCacheStore();
    await cache.saveChannels('alice', ['general@channel']);
    await cache.saveChat(
      'alice',
      CachedChat(
        chat: 'general@channel',
        // id больше серверных, чтобы кэш не перетирался свежей историей.
        messages: [msg(100, 'секрет'), msg(101, 'ещё')],
        hasMore: false,
      ),
    );
    final auth = MemoryAuth(initial: const Credentials(username: 'alice', token: 't'));
    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add((_, _, _) async => throw unauthorized);
    final container = _container(api, auth: auth, cache: cache);
    await _pump(tester, container);

    // Кэш показан сразу после запуска.
    expect(find.text('general@channel'), findsOneWidget);

    // Фоновая проверка получает 401 — сессия истекла, экран входа,
    // кэш больше не виден.
    await container.read(workspaceProvider.notifier).pollOnce();
    await tester.pumpAndSettle();
    expect(find.text('Вход'), findsOneWidget);
    expect(find.text('секрет'), findsNothing);
    expect(find.text('general@channel'), findsNothing);
    // Данные аккаунта не удалены (для повторного входа).
    expect((await cache.loadChats('alice')).containsKey('general@channel'), isTrue);

    // Повторный вход в тот же аккаунт — кэш снова виден.
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add(_incoming([1, 2]));
    await tester.enterText(find.byType(TextField).at(0), 'alice');
    await tester.enterText(find.byType(TextField).at(1), 'pw');
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(find.text('general@channel'), findsOneWidget);
    await tester.tap(find.text('general@channel'));
    await tester.pumpAndSettle();
    expect(find.text('секрет'), findsOneWidget);
  });

  testWidgets('возвращение в приложение сразу запускает проверку обновлений', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = FakeChatApi();
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add((_, _, _) async => pageOf([1]));
    final notifier = FakeChatNotifier();
    final container = _container(api, notifier: notifier);
    await _pump(tester, container);

    // Возвращение в приложение (lifecycle resume).
    api.channelsHandler = () async => ['general@channel'];
    api.messageHandlers.add((_, _, _) async => pageOf([1, 2]));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c == 'channels').length, greaterThanOrEqualTo(2));
    expect(container.read(workspaceProvider).channels, ['general@channel']);
  });
}
