import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab4/data/api/chat_api.dart';
import 'package:lab4/data/models/cached_chat.dart';
import 'package:lab4/data/models/chat_message.dart';
import 'package:lab4/data/storage/auth_storage.dart';
import 'package:lab4/data/storage/cache_file_system.dart';
import 'package:lab4/data/storage/image_cache_store.dart';
import 'package:lab4/data/storage/message_cache_store.dart';
import 'package:lab4/data/storage/notification_store.dart';
import 'package:lab4/data/storage/outgoing_storage.dart';
import 'package:lab4/state/models/outgoing_message.dart';
import 'package:lab4/state/notification_payload.dart';
import 'package:lab4/state/session.dart';
import 'package:lab4/state/workspace.dart';

import '../helpers.dart';

void main() {
  group('кэш сообщений (файлы, лимиты)', () {
    test('сохранение и чтение переписки по аккаунтам', () async {
      final fs = MemoryFileSystem();
      final store = FileMessageCacheStore(fs);
      await store.saveChannels('alice', ['1@channel', 'b@channel']);
      await store.saveChat(
        'alice',
        CachedChat(
          chat: '1@channel',
          messages: [msg(1, 'a'), msg(2, 'b')],
          hasMore: true,
        ),
      );
      expect(await store.loadChannels('alice'), ['1@channel', 'b@channel']);
      final loaded = await store.loadChats('alice');
      expect(loaded['1@channel']!.messages.map((m) => m.id), [1, 2]);
      expect(loaded['1@channel']!.hasMore, isTrue);
      // Другой аккаунт не видит чужой кэш.
      expect(await store.loadChats('bob'), isEmpty);
      expect(await store.loadChannels('bob'), isNull);
      // Явный выход удаляет локальные данные аккаунта.
      await store.clearAccount('alice');
      expect(await store.loadChats('alice'), isEmpty);
      expect(await store.loadChannels('alice'), isNull);
      expect(await store.loadChats('bob'), isEmpty);
    });

    test('картинки (надпись) переживают сериализацию кэша', () async {
      final fs = MemoryFileSystem();
      final store = FileMessageCacheStore(fs);
      final img = ChatMessage(
        id: 5,
        from: 'bob',
        to: '1@channel',
        time: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        imageLink: 'bob/pic.png',
      );
      await store.saveChat('u', CachedChat(chat: '1@channel', messages: [img], hasMore: false));
      final loaded = (await store.loadChats('u'))['1@channel']!.messages.single;
      expect(loaded.imageLink, 'bob/pic.png');
      expect(loaded.isImage, isTrue);
      expect(loaded.text, isNull);
    });

    test('лимит кэша: удаляются давно не открывавшиеся каналы (LRU)', () async {
      final fs = MemoryFileSystem();
      // Вычисляем размер одного канала и ставим лимит на уровне ~2.5 каналов.
      CachedChat big(String chat, int seed) => CachedChat(
        chat: chat,
        messages: [
          for (var i = 0; i < 20; i++)
            ChatMessage(
              id: seed + i,
              from: 'bob',
              to: chat,
              time: DateTime.fromMillisecondsSinceEpoch(1700000000000 + i),
              text: 'x' * 30,
            ),
        ],
        hasMore: false,
      );
      final probe = FileMessageCacheStore(MemoryFileSystem());
      for (final chat in ['A@channel', 'B@channel', 'C@channel']) {
        await probe.saveChat('probe', big(chat, 100));
      }
      final unit = (await probe.sizeOf('probe')) ~/ 3;
      // Лимит: 3 канала целиком не влезут (3 * unit > max), 2 — влезут
      // (target = 80% max ≥ 2 * unit).
      final probeSizes = <int>[];
      for (final chat in ['A@channel', 'B@channel', 'C@channel']) {
        final p = FileMessageCacheStore(MemoryFileSystem());
        await p.saveChat('probe', big(chat, 100));
        probeSizes.add(await p.sizeOf('probe'));
      }
      final maxSize = probeSizes.reduce((a, b) => a > b ? a : b);
      final max = (maxSize * 2.6).ceil();
      expect(unit, greaterThan(0));
      final store = FileMessageCacheStore(fs, maxMessageCacheBytes: max);
      await store.saveChat('u', big('A@channel', 1));
      await store.saveChat('u', big('B@channel', 100));
      // Касаемся A, чтобы он стал «свежее» B.
      await store.saveChat('u', big('A@channel', 1));
      await store.saveChat('u', big('C@channel', 200));
      final chats = await store.loadChats('u');
      // После превышения лимита остались самые свежие (A и C), давний B удалён.
      expect(chats.keys, containsAll(['A@channel', 'C@channel']));
      expect(chats.containsKey('B@channel'), isFalse);
      expect(await store.sizeOf('u'), lessThanOrEqualTo(max));
      // Размер лимита (20 МБ) — значение по умолчанию.
      expect(FileMessageCacheStore.defaultMaxMessageCacheBytes, 20 * 1024 * 1024);
    });
  });

  group('кэш изображений (лимиты)', () {
    test('сохранение/чтение миниатюр и полных, лимит и порядок удаления', () async {
      final fs = MemoryFileSystem();
      // 300 байт лимит, цель после чистки — 80% = 240.
      final store = FileImageCacheStore(fs, maxImageCacheBytes: 300);
      Uint8List bytes(int n) => Uint8List(n);
      await store.saveThumb('u', 'a.png', bytes(100));
      await store.saveFull('u', 'a.png', bytes(150));
      expect(await store.readThumb('u', 'a.png'), isNotNull);
      expect(await store.readFull('u', 'a.png'), isNotNull);
      expect(await store.sizeOf('u'), 250);

      // Переполняем: добавляется миниатюра и полная картинка другого
      // сообщения. 100+150+100+150 = 500 > 300.
      await store.saveThumb('u', 'b.png', bytes(100));
      // 100+150+100 = 350 > 300 → удаляется самая старая полная (a, 150) → 200.
      expect(await store.sizeOf('u'), 200);
      expect(await store.readFull('u', 'a.png'), isNull);
      expect(await store.readThumb('u', 'a.png'), isNotNull);
      await store.saveFull('u', 'b.png', bytes(150));
      // 200 + 150 = 350 > 300 → удаляется самая старая полная (b), остаются
      // миниатюры 100 + 100 = 200.
      expect(await store.sizeOf('u'), lessThanOrEqualTo(300));
      // Миниатюры в приоритете перед полными: обе на месте.
      expect(await store.readThumb('u', 'a.png'), isNotNull);
      expect(await store.readThumb('u', 'b.png'), isNotNull);
      expect(await store.readFull('u', 'b.png'), isNull);
      // Кэш разделён по аккаунтам.
      expect(await store.readThumb('other', 'a.png'), isNull);
      await store.clearAccount('u');
      expect(await store.readThumb('u', 'a.png'), isNull);
    });
  });

  group('уведомления, непрочитанные, тихий режим', () {
    /// Предзагружает ответы сервера для фоновой синхронизации каналов
    /// (она запускается после loadChannels).
    void initialPages(FakeChatApi api, Map<String, List<int>> byChat) {
      final channels = byChat.keys.toList();
      api.channelsHandler = () async => channels;
      api.messageHandlers.addAll([
        for (final ids in byChat.values)
          (_, _, _) async => pageOf(ids),
      ]);
    }

    test('первая загрузка канала не уведомляет и не считает непрочитанным', () async {
      final api = FakeChatApi();
      initialPages(api, {'1@channel': [1, 2, 3]});
      final notifier = FakeChatNotifier();
      final c = authedContainer(api, notifier: notifier);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      // Канал не открыт, но стартовая история уже получена — не счётчик.
      expect(ws.unreadOf('1@channel'), 0);
      expect(notifier.shown, isEmpty);
      // Базовая линия установлена и сохранена.
      await ws.flushNotifications();
      expect(ws.notificationOf('1@channel').synced, isTrue);
      expect(ws.notificationOf('1@channel').lastNotifiedId, 3);
    });

    test('новое сообщение в другом канале: счётчик + одно уведомление с числом', () async {
      final api = FakeChatApi();
      initialPages(api, {
        '1@channel': [1],
        'b@channel': [1],
      });
      final notifier = FakeChatNotifier();
      final c = authedContainer(api, notifier: notifier);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      expect(notifier.shown, isEmpty);

      // Следующая проверка: в b@channel пришли два сообщения, в 1-м — ничего.
      api.messageHandlers
        ..add((_, _, _) async => pageOf([1]))
        ..add((_, _, _) async => pageOf([1, 10, 11]));
      await ws.pollOnce();
      await settle();
      await settle();
      expect(ws.unreadOf('b@channel'), 2);
      expect(ws.unreadOf('1@channel'), 0);
      expect(notifier.shown.length, 1);
      final n = notifier.shown.single;
      expect(n.title, contains('b@channel'));
      expect(n.body, contains('2'));
      expect(n.payload, buildNotificationPayload('u', 'b@channel'));
      final parsed = parseNotificationPayload(n.payload);
      expect(parsed?.account, 'u');
      expect(parsed?.chat, 'b@channel');
    });

    test('собственные сообщения не уведомляют', () async {
      final api = FakeChatApi();
      initialPages(api, {'1@channel': [1]});
      final notifier = FakeChatNotifier();
      final c = authedContainer(api, notifier: notifier, username: 'alice');
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      api.messageHandlers.add(
        (_, _, _) async => HistoryPage(
          messages: [msg(1, 'old', from: 'bob'), msg(5, 'моё', from: 'alice')],
          hasMore: false,
        ),
      );
      await ws.pollOnce();
      await settle();
      expect(notifier.shown, isEmpty);
      expect(ws.unreadOf('1@channel'), 0);
    });

    test('сообщение в открытом чате не уведомляет и сразу прочитано', () async {
      final api = FakeChatApi();
      initialPages(api, {'1@channel': [1]});
      final notifier = FakeChatNotifier();
      final c = authedContainer(api, notifier: notifier);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      ws.openChat('1@channel');
      await settle();
      ws.onNewMessage(msg(2, 'новое', from: 'bob', to: '1@channel'));
      await settle();
      expect(notifier.shown, isEmpty);
      expect(ws.unreadOf('1@channel'), 0);
    });

    test('тихий режим: уведомлений нет, счётчик растёт', () async {
      final api = FakeChatApi();
      initialPages(api, {
        '1@channel': [1],
        'b@channel': [1],
      });
      final notifier = FakeChatNotifier();
      final c = authedContainer(api, notifier: notifier);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      ws.setMuted('b@channel', true);
      expect(ws.isMuted('b@channel'), isTrue);
      api.messageHandlers
        ..add((_, _, _) async => pageOf([1]))
        ..add((_, _, _) async => pageOf([1, 10]));
      await ws.pollOnce();
      await settle();
      await settle();
      expect(ws.unreadOf('b@channel'), 1);
      expect(notifier.shown, isEmpty);
      await ws.flushNotifications();
      expect((await c.read(notificationStoreProvider).load('u'))['b@channel']!.muted, isTrue);
    });

    test('отказ в разрешении: счётчики продолжают работать, уведомлений нет', () async {
      final api = FakeChatApi();
      initialPages(api, {
        '1@channel': [1],
        'b@channel': [1],
      });
      final notifier = FakeChatNotifier(permissionGranted: false);
      final c = authedContainer(api, notifier: notifier);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      api.messageHandlers
        ..add((_, _, _) async => pageOf([1]))
        ..add((_, _, _) async => pageOf([1, 10]));
      await ws.pollOnce();
      await settle();
      await settle();
      expect(ws.unreadOf('b@channel'), 1);
      expect(notifier.shown, isEmpty);
    });

    test('повторная загрузка тех же сообщений не создаёт новых уведомлений, в т.ч. после перезапуска', () async {
      final api = FakeChatApi();
      initialPages(api, {
        '1@channel': [1],
        'b@channel': [1],
      });
      final notifierStore = MemoryNotificationStore();
      final notifier = FakeChatNotifier();
      final c1 = authedContainer(
        api,
        notifier: notifier,
        notificationStore: notifierStore,
      );
      final ws1 = c1.read(workspaceProvider.notifier);
      await settle();
      await ws1.loadChannels();
      await settle();
      await settle();
      // Первая проверка: в b@channel появилось сообщение 10.
      api.messageHandlers
        ..add((_, _, _) async => pageOf([1]))
        ..add((_, _, _) async => pageOf([1, 10]));
      await ws1.pollOnce();
      await settle();
      await settle();
      expect(notifier.shown.length, 1);
      expect(ws1.unreadOf('b@channel'), 1);
      await ws1.flushNotifications();
      c1.dispose();

      // «Перезапуск»: тот же сервер отдаёт те же сообщения.
      final api2 = FakeChatApi();
      initialPages(api2, {
        '1@channel': [1],
        'b@channel': [1, 10],
      });
      api2.messageHandlers
        ..add((_, _, _) async => pageOf([1]))
        ..add((_, _, _) async => pageOf([1, 10]));
      final notifier2 = FakeChatNotifier();
      final c2 = authedContainer(
        api2,
        notifier: notifier2,
        notificationStore: notifierStore,
      );
      final ws2 = c2.read(workspaceProvider.notifier);
      await settle();
      expect(ws2.unreadOf('b@channel'), 1);
      await ws2.loadChannels();
      await settle();
      await settle();
      await ws2.pollOnce();
      await settle();
      await settle();
      expect(notifier2.shown, isEmpty);
      expect(ws2.unreadOf('b@channel'), 1);
    });

    test('открытие чата сбрасывает счётчик; прочтение сохраняется после перезапуска', () async {
      final api = FakeChatApi();
      initialPages(api, {'1@channel': [1]});
      final notifierStore = MemoryNotificationStore();
      final c = authedContainer(api, notificationStore: notifierStore);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      api.messageHandlers.add((_, _, _) async => pageOf([1, 10, 11]));
      await ws.pollOnce();
      await settle();
      await settle();
      expect(ws.unreadOf('1@channel'), 2);

      ws.openChat('1@channel');
      await settle();
      expect(ws.unreadOf('1@channel'), 0);
      await ws.flushNotifications();
      expect((await notifierStore.load('u'))['1@channel']!.unread, 0);
    });

    test('чтение старых сообщений: новые не сбрасывают позицию и показываются кнопкой', () async {
      final api = FakeChatApi();
      initialPages(api, {'1@channel': [1]});
      final notifier = FakeChatNotifier();
      final c = authedContainer(api, notifier: notifier);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      ws.openChat('1@channel');
      await settle();
      // Пользователь прокрутил к старым сообщениям (не в конце ленты).
      ws.setAtBottom('1@channel', false);
      ws.onNewMessage(msg(2, 'новое', from: 'bob', to: '1@channel'));
      await settle();
      final view = ws.chatOf('1@channel');
      expect(view.bufferedNew, 1);
      expect(ws.unreadOf('1@channel'), 1);
      // В открытом чате уведомление не показывается.
      expect(notifier.shown, isEmpty);
      // Кнопка «Новые сообщения» ведёт к концу: буфер и счётчик сбрасываются.
      ws.setAtBottom('1@channel', true);
      expect(ws.chatOf('1@channel').bufferedNew, 0);
      expect(ws.unreadOf('1@channel'), 0);
    });

    test('подгрузка старых страниц не увеличивает счётчик', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel'];
      api.messageHandlers.add((_, _, _) async => pageOf([10, 11], hasMore: true));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      ws.openChat('1@channel');
      await settle();
      api.messageHandlers.add((_, _, _) async => pageOf([5, 6], hasMore: false));
      await ws.loadOlder('1@channel');
      expect(ws.unreadOf('1@channel'), 0);
    });

    test('настройки уведомлений и прочтение переживают перезапуск', () async {
      final store = MemoryNotificationStore();
      await store.save('u', {
        '1@channel': const ChannelNotificationState(unread: 3, muted: true, lastReadId: 7, lastNotifiedId: 10, synced: true),
      });
      final loaded = await store.load('u');
      expect(loaded['1@channel']!.unread, 3);
      expect(loaded['1@channel']!.muted, isTrue);
      expect(loaded['1@channel']!.lastReadId, 7);
      expect(loaded['1@channel']!.synced, isTrue);
    });
  });

  group('офлайн-режим и кэш', () {
    test('без сети показываются сохранённые каналы и переписка', () async {
      final cache = MemoryMessageCacheStore();
      await cache.saveChannels('u', ['1@channel', 'b@channel']);
      await cache.saveChat(
        'u',
        CachedChat(chat: '1@channel', messages: [msg(1, 'старое'), msg(2, 'ещё')], hasMore: false),
      );
      final api = FakeChatApi();
      api.channelsHandler = () async => throw network;
      api.messageHandlers.add((_, _, _) async => throw network);
      final c = authedContainer(api, cache: cache);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      expect(c.read(workspaceProvider).channels, ['1@channel', 'b@channel']);
      expect(ws.chatOf('1@channel').messages.map((m) => m.id), [1, 2]);
      expect(ws.chatOf('1@channel').fromCache, isTrue);

      await ws.loadChannels(force: true);
      await settle();
      // Ошибка обновления не стирает кэш.
      expect(c.read(workspaceProvider).channels, ['1@channel', 'b@channel']);
      expect(c.read(workspaceProvider).offline, isTrue);
      expect(c.read(workspaceProvider).channelsError?.kind, ApiErrorKind.network);

      ws.openChat('1@channel');
      await settle();
      expect(ws.chatOf('1@channel').messages.map((m) => m.id), [1, 2]);
      expect(ws.chatOf('1@channel').refreshError?.kind, ApiErrorKind.network);
      expect(ws.chatOf('1@channel').fromCache, isTrue);
    });

    test('канал ещё не загружался — без сети показывается ошибка «не загружен»', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel'];
      // Ответ для фоновой синхронизации после loadChannels...
      api.messageHandlers.add((_, _, _) async => throw network);
      // ...и для открытия чата.
      api.messageHandlers.add((_, _, _) async => throw network);
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      await settle();
      ws.openChat('1@channel');
      await settle();
      final view = ws.chatOf('1@channel');
      expect(view.messages, isEmpty);
      expect(view.loaded, isFalse);
      expect(view.error?.kind, ApiErrorKind.network);
    });

    test('объединение кэша с ответом сервера: без дубликатов по id', () async {
      final cache = MemoryMessageCacheStore();
      await cache.saveChat(
        'u',
        CachedChat(chat: '1@channel', messages: [msg(1, 'a'), msg(2, 'b')], hasMore: true),
      );
      final api = FakeChatApi();
      api.messageHandlers.add((_, _, _) async => pageOf([2, 3], prefix: 's'));
      final c = authedContainer(api, cache: cache);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      final ids = ws.chatOf('1@channel').messages.map((m) => m.id).toList();
      expect(ids, [1, 2, 3]);
      // Сохранено обратно в кэш.
      final saved = (await cache.loadChats('u'))['1@channel']!;
      expect(saved.messages.map((m) => m.id), [1, 2, 3]);
    });

    test('картинки: миниатюра из кэша, полная — из кэша после загрузки', () async {
      final imageCache = MemoryImageCacheStore();
      final downloader = FakeImageDownloader();
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel'];
      api.messageHandlers.add(
        (_, _, _) async => HistoryPage(
          messages: [
            ChatMessage(
              id: 1,
              from: 'bob',
              to: '1@channel',
              time: DateTime.now(),
              imageLink: 'bob/pic.png',
            ),
          ],
          hasMore: false,
        ),
      );
      final c = authedContainer(api, imageCache: imageCache, downloader: downloader);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      // Фоновая загрузка миниатюры и полной картинки в кэш.
      await settle();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(await imageCache.readThumb('u', 'bob/pic.png'), isNotNull);
      expect(await imageCache.readFull('u', 'bob/pic.png'), isNotNull);
      expect(downloader.requested, contains('https://test/thumb/bob/pic.png'));
      expect(downloader.requested, contains('https://test/img/bob/pic.png'));
    });
  });

  group('очередь исходящих', () {
    Future<void> openWithOffline(FakeChatApi api, WorkspaceNotifier ws) async {
      api.messageHandlers.add((_, _, _) async => pageOf([1]));
      await settle();
      ws.openChat('1@channel');
      await settle();
    }

    test('без сети сообщение сразу в переписке со статусом «В очереди» и сохраняется', () async {
      final outgoing = MemoryOutgoingStorage();
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw network;
      final c = authedContainer(api, outgoing: outgoing);
      final ws = c.read(workspaceProvider.notifier);
      await openWithOffline(api, ws);
      await ws.enqueueText('1@channel', 'потом', 'l1');
      await settle();
      final view = ws.chatOf('1@channel');
      expect(view.outgoing.single.kind, OutgoingKind.queued);
      expect(view.outgoing.single.text, 'потом');
      expect((await outgoing.load('u'))['1@channel']!.single.localId, 'l1');
    });

    test('сообщение в очереди можно изменить и отменить до начала отправки', () async {
      final api = FakeChatApi();
      // Отправка «держится в очереди»: нет связи.
      api.sendHandler = (_, _, _) async => throw network;
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await openWithOffline(api, ws);
      await ws.enqueueText('1@channel', 'старый', 'l1');
      await settle();
      expect(ws.editQueued('1@channel', 'l1', 'новый'), isTrue);
      expect(ws.chatOf('1@channel').outgoing.single.text, 'новый');
      expect(ws.cancelQueued('1@channel', 'l1'), isTrue);
      expect(ws.chatOf('1@channel').outgoing, isEmpty);
      expect(api.sentTexts, ['старый']);
    });

    test('в канале сообщения уходят по одному в порядке добавления', () async {
      final api = FakeChatApi();
      final completers = <Completer<int>>[];
      api.sendHandler = (from, to, text) {
        final c = Completer<int>();
        completers.add(c);
        return c.future;
      };
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await openWithOffline(api, ws);
      await ws.enqueueText('1@channel', 'первое', 'l1');
      await settle();
      await ws.enqueueText('1@channel', 'второе', 'l2');
      await settle();
      // Второе не ушло, пока первое не подтверждено.
      expect(api.sentTexts, ['первое']);
      completers[0].complete(100);
      await settle();
      await settle();
      expect(api.sentTexts, ['первое', 'второе']);
      completers[1].complete(101);
      await settle();
      expect(ws.chatOf('1@channel').messages.map((m) => m.id), containsAll([1, 100, 101]));
    });

    test('неподтверждённое сообщение блокирует только свой канал', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel', 'b@channel'];
      api.sendHandler = (from, to, text) async {
        if (text == 'первое') throw indeterminate;
        return 500;
      };
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await settle();
      api.messageHandlers.add((chat, _, _) async => pageOf(chat == '1@channel' ? [1] : [2]));
      ws.openChat('1@channel');
      ws.openChat('b@channel');
      await settle();
      await ws.enqueueText('1@channel', 'первое', 'l1');
      await settle();
      await ws.enqueueText('1@channel', 'второе', 'l2');
      await settle();
      // Очередь первого канала ждёт, второе не отправлено.
      expect(api.sentTexts.where((t) => t == 'второе'), isEmpty);
      await ws.enqueueText('b@channel', 'в другой', 'l3');
      await settle();
      await settle();
      expect(api.sentTexts, contains('в другой'));
      expect(ws.chatOf('1@channel').outgoing.first.kind, OutgoingKind.indeterminate);
    });

    test('удаление неподтверждённого из очереди не удаляет его с сервера (и позволяет идти дальше)', () async {
      final api = FakeChatApi();
      api.sendHandler = (from, to, text) async {
        if (text == 'первое') throw indeterminate;
        return 700;
      };
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await openWithOffline(api, ws);
      await ws.enqueueText('1@channel', 'первое', 'l1');
      await settle();
      await ws.enqueueText('1@channel', 'второе', 'l2');
      await settle();
      expect(api.sentTexts, ['первое']);
      ws.removeFromQueue('1@channel', 'l1');
      await settle();
      await settle();
      expect(ws.chatOf('1@channel').outgoing.where((m) => m.localId == 'l1'), isEmpty);
      expect(api.sentTexts, ['первое', 'второе']);
    });

    test('очередь сохраняется после перезапуска и отправляется при запуске с сессией', () async {
      final outgoing = MemoryOutgoingStorage();
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw network;
      final c1 = authedContainer(api, outgoing: outgoing);
      final ws1 = c1.read(workspaceProvider.notifier);
      await openWithOffline(api, ws1);
      await ws1.enqueueText('1@channel', 'в очереди', 'l1');
      await settle();
      c1.dispose();

      final api2 = FakeChatApi();
      api2.messageHandlers.add((_, _, _) async => pageOf([1]));
      api2.sendHandler = (_, _, _) async => 55;
      final c2 = authedContainer(api2, outgoing: outgoing);
      c2.read(workspaceProvider.notifier);
      await settle();
      await settle();
      // Очередь восстановилась и отправилась без открытия чата.
      expect(api2.sentTexts, ['в очереди']);
    });

    test('401 приостанавливает отправку; после входа в тот же аккаунт очередь продолжается', () async {
      final outgoing = MemoryOutgoingStorage();
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw unauthorized;
      final auth = MemoryAuth(initial: const Credentials(username: 'u', token: 't'));
      final c = authedContainerWithSession(api, auth, outgoing: outgoing);
      final controller = c.read(sessionControllerProvider.notifier);
      await settle();
      expect(await controller.login('u', 'p'), isNull);
      await settle();
      final ws = c.read(workspaceProvider.notifier);
      ws.openChat('1@channel');
      await settle();
      await ws.enqueueText('1@channel', 'при 401', 'l1');
      await settle();
      await settle();
      // 401 — сессия завершена, вход показан; данные аккаунта сохранены.
      expect(c.read(sessionControllerProvider), isA<SessionAnonymous>());
      expect((await outgoing.load('u'))['1@channel']!.single.kind, OutgoingKind.queued);

      // Вход тем же аккаунтом: очередь продолжает отправляться.
      api.sendHandler = (_, _, _) async => 321;
      expect(await controller.login('u', 'p'), isNull);
      // Ждём, пока восстановленная очередь продолжит отправку (экран
      // чатов после входа читает рабочее пространство).
      for (var i = 0; i < 50 && api.sentTexts.length < 2; i++) {
        c.read(workspaceProvider);
        await settle();
      }
      expect(api.sentTexts.length, greaterThanOrEqualTo(2));
      expect(api.sentTexts.last, 'при 401');
    });

    test('явный выход удаляет очередь', () async {
      final outgoing = MemoryOutgoingStorage();
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw network;
      final auth = MemoryAuth(initial: const Credentials(username: 'u', token: 't'));
      final c = authedContainerWithSession(api, auth, outgoing: outgoing);
      final controller = c.read(sessionControllerProvider.notifier);
      await settle();
      await controller.login('u', 'p');
      await settle();
      final ws = c.read(workspaceProvider.notifier);
      ws.openChat('1@channel');
      await settle();
      await ws.enqueueText('1@channel', 'уйдёт с выходом', 'l1');
      await settle();
      await controller.logout();
      expect(await outgoing.load('u'), isEmpty);
    });
  });

  group('переход из уведомления', () {
    test('нажатие на уведомление открывает нужный канал', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel', 'b@channel'];
      final notifier = FakeChatNotifier();
      final c = authedContainer(api, notifier: notifier);
      // Глобальный слушатель нажатий (в приложении его создаёт ChatApp).
      c.read(notificationTapListenerProvider);
      c.read(workspaceProvider.notifier);
      await settle();
      notifier.tap(buildNotificationPayload('u', 'b@channel'));
      await settle();
      expect(c.read(workspaceProvider).selectedChat, 'b@channel');
    });

    test('запуск из уже доставленного уведомления открывает канал', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel', 'b@channel'];
      final notifier = FakeChatNotifier()
        ..launchPayload = buildNotificationPayload('u', 'b@channel');
      final c = authedContainer(api, notifier: notifier);
      c.read(notificationTapListenerProvider);
      c.read(workspaceProvider.notifier);
      await settle();
      await settle();
      expect(c.read(workspaceProvider).selectedChat, 'b@channel');
    });

    test('если сессия истекла — сначала вход, затем открытие того же канала', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel', 'b@channel'];
      api.messageHandlers
        ..add((_, _, _) async => pageOf([1]))
        ..add((_, _, _) async => pageOf([2]));
      final auth = MemoryAuth();
      final notifier = FakeChatNotifier();
      final c = authedContainerWithSession(api, auth, notifier: notifier);
      c.read(notificationTapListenerProvider);
      final controller = c.read(sessionControllerProvider.notifier);
      await settle();
      expect(c.read(sessionControllerProvider), isA<SessionAnonymous>());
      // Уведомление нажали, когда сессия не активна.
      notifier.tap(buildNotificationPayload('u', 'b@channel'));
      await settle();
      expect(c.read(pendingOpenProvider)?.chat, 'b@channel');
      expect(c.read(workspaceProvider).selectedChat, isNull);

      // Вход в тот же аккаунт — запрос на открытие ожидает экран чатов.
      expect(await controller.login('u', 'p'), isNull);
      await settle();
      expect(c.read(pendingOpenProvider)?.chat, 'b@channel');
      expect(c.read(pendingOpenProvider)?.account, 'u');
    });
  });

  group("разбор ошибок Dio", () {
    Future<ApiException> failureOf(DioExceptionType type) async {
      final dio = Dio(BaseOptions(baseUrl: "https://test"));
      dio.httpClientAdapter = _FailingAdapter(type);
      final api = DioChatApi(baseUrl: "https://test", dio: dio);
      try {
        await api.channels();
      } on ApiException catch (e) {
        return e;
      }
      fail("ожидалась ошибка");
    }

    test("нет соединения: запрос точно не ушёл — network", () async {
      // Раньше connectionError считался неопределённым результатом, и
      // сообщение без сети получало «Не удалось подтвердить отправку».
      final e = await failureOf(DioExceptionType.connectionError);
      expect(e.kind, ApiErrorKind.network);
    });

    test("таймаут соединения — network", () async {
      final e = await failureOf(DioExceptionType.connectionTimeout);
      expect(e.kind, ApiErrorKind.network);
    });

    test("обрыв после отправки — неопределённый результат", () async {
      // Чтение (GET) можно повторить безопасно: таймаут ответа — network.
      final get = await failureOf(DioExceptionType.receiveTimeout);
      expect(get.kind, ApiErrorKind.network);
    });

    test("POST таймаут ответа — неопределённый результат", () async {
      final dio = Dio(BaseOptions(baseUrl: "https://test"));
      dio.httpClientAdapter = _FailingAdapter(DioExceptionType.receiveTimeout);
      final api = DioChatApi(baseUrl: "https://test", dio: dio);
      try {
        await api.sendText(from: "a", to: "b", text: "hi");
        fail("ожидалась ошибка");
      } on ApiException catch (e) {
        expect(e.kind, ApiErrorKind.indeterminate);
      }
    });


    test("POST без подтверждения — неопределённый результат", () async {
      final dio = Dio(BaseOptions(baseUrl: "https://test"));
      dio.httpClientAdapter = _FailingAdapter(DioExceptionType.sendTimeout);
      final api = DioChatApi(baseUrl: "https://test", dio: dio);
      try {
        await api.sendText(from: "a", to: "b", text: "hi");
        fail("ожидалась ошибка");
      } on ApiException catch (e) {
        expect(e.kind, ApiErrorKind.indeterminate);
      }
    });
  });

}
/// Адаптер Dio, который всегда падает указанным типом ошибки.
class _FailingAdapter implements HttpClientAdapter {
  _FailingAdapter(this.type);

  final DioExceptionType type;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    throw DioException(requestOptions: options, type: type);
  }

  @override
  void close({bool force = false}) {}
}
