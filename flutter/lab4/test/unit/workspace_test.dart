import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab4/data/models/chat_message.dart';
import 'package:lab4/data/storage/auth_storage.dart';
import 'package:lab4/data/storage/draft_storage.dart';
import 'package:lab4/data/storage/outgoing_storage.dart';
import 'package:lab4/state/models/outgoing_message.dart';
import 'package:lab4/state/session.dart';
import 'package:lab4/state/workspace.dart';

import '../helpers.dart';

void main() {
  group('каналы', () {
    test('загрузка, сортировка и повтор после ошибки', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => throw network;
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      expect(c.read(workspaceProvider).channelsError?.kind, ApiErrorKind.network);

      api.channelsHandler = () async => ['z', 'A', 'b'];
      await ws.loadChannels(force: true);
      final state = c.read(workspaceProvider);
      expect(state.channels, ['A', 'b', 'z']);
      expect(state.channelsError, isNull);
      expect(state.channelsLoaded, isTrue);
    });

    test('повторное обновление не стирает уже загруженные каналы', () async {
      final api = FakeChatApi();
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await ws.loadChannels();
      api.channelsHandler = () async => throw server;
      await ws.loadChannels(force: true);
      final state = c.read(workspaceProvider);
      expect(state.channels, ['1@channel', 'b@channel']);
      expect(state.channelsError?.kind, ApiErrorKind.server);
    });

    test('повторный вызов loadChannels без force не делает запрос', () async {
      final api = FakeChatApi();
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      await ws.loadChannels();
      expect(api.calls.where((e) => e == 'channels').length, 1);
    });
  });

  group('чат и пагинация', () {
    test('первая страница и подгрузка старых без дублей', () async {
      final api = FakeChatApi();
      api.messageHandlers.add((_, _, _) async => pageOf([3, 2], hasMore: true));
      api.messageHandlers.add((_, beforeId, _) async {
        expect(beforeId, 2);
        return pageOf([2, 1], hasMore: false);
      });
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      expect(ws.chatOf('1@channel').messages.map((m) => m.id), [2, 3]);
      expect(ws.chatOf('1@channel').hasMore, isTrue);

      await ws.loadOlder('1@channel');
      expect(ws.chatOf('1@channel').messages.map((m) => m.id), [1, 2, 3]);
      expect(ws.chatOf('1@channel').hasMore, isFalse);
    });

    test('ошибка подгрузки старых сохраняет уже загруженные сообщения', () async {
      final api = FakeChatApi();
      api.messageHandlers.add((_, _, _) async => pageOf([3, 2], hasMore: true));
      api.messageHandlers.add((_, _, _) async => throw network);
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      await ws.loadOlder('1@channel');
      final view = ws.chatOf('1@channel');
      expect(view.messages.map((m) => m.id), [2, 3]);
      expect(view.olderError?.kind, ApiErrorKind.network);
      expect(view.loadingOlder, isFalse);
    });

    test('ошибка обновления не стирает сообщения', () async {
      final api = FakeChatApi();
      api.messageHandlers.add((_, _, _) async => pageOf([2, 3]));
      api.messageHandlers.add((_, _, _) async => throw server);
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      await ws.refreshChat('1@channel');
      final view = ws.chatOf('1@channel');
      expect(view.messages.map((m) => m.id), [2, 3]);
      expect(view.refreshError?.kind, ApiErrorKind.server);
    });

    test('ответ старого чата не подменяет текущий чат', () async {
      final api = FakeChatApi();
      final slow = Completer<HistoryPage>();
      final fast = Completer<HistoryPage>();
      api.messageHandlers.add((_, _, _) => slow.future);
      api.messageHandlers.add((_, _, _) => fast.future);
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();

      ws.openChat('A@channel');
      ws.openChat('B@channel');
      fast.complete(pageOf([10, 11], prefix: 'B'));
      await settle();
      expect(ws.chatOf('B@channel').messages.map((m) => m.text), ['B10', 'B11']);
      expect(ws.chatOf('A@channel').messages, isEmpty);

      // Ответ для A приходит позже — он не должен подменить текущий B.
      slow.complete(pageOf([1, 2], prefix: 'A'));
      await settle();
      expect(ws.chatOf('B@channel').messages.map((m) => m.text), ['B10', 'B11']);
      // При этом ответ остался в состоянии своего (уже не открытого) чата A,
      // а не выбранного.
      expect(ws.state.selectedChat, 'B@channel');
    });

    test('401 на защищённом запросе завершает сессию', () async {
      final api = FakeChatApi();
      api.messageHandlers.add((_, _, _) async => throw unauthorized);
      final c = authedContainer(api);
      await settle();
      c.read(workspaceProvider.notifier).openChat('1@channel');
      await settle();
      expect(c.read(sessionControllerProvider), isA<SessionAnonymous>());
    });

    test('новое сообщение с WebSocket добавляется без дублей', () async {
      final api = FakeChatApi();
      api.messageHandlers.add((_, _, _) async => pageOf([1, 2]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      ws.onNewMessage(msg(3, 'new'));
      ws.onNewMessage(msg(3, 'new'));
      ws.onNewMessage(msg(2, 'dup'));
      expect(ws.chatOf('1@channel').messages.map((m) => m.id), [1, 2, 3]);
    });
  });

  group('черновики', () {
    test('черновик сохраняется и восстанавливается после перезапуска', () async {
      final drafts = MemoryDraftStorage();
      final api = FakeChatApi();
      final c1 = authedContainer(api, drafts: drafts);
      final ws1 = c1.read(workspaceProvider.notifier);
      await settle();
      ws1.updateDraft('A@channel', 'черновик A');
      ws1.updateDraft('B@channel', 'черновик B');
      await ws1.flushDrafts();
      c1.dispose();

      final c2 = authedContainer(api, drafts: drafts);
      c2.read(workspaceProvider.notifier);
      await settle();
      expect(c2.read(workspaceProvider).drafts['A@channel'], 'черновик A');
      expect(c2.read(workspaceProvider).drafts['B@channel'], 'черновик B');
    });

    test('черновики разделены по пользователям', () async {
      final drafts = MemoryDraftStorage();
      final api = FakeChatApi();
      final c1 = authedContainer(api, username: 'alice', drafts: drafts);
      await settle();
      c1.read(workspaceProvider.notifier).updateDraft('1@channel', 'alice draft');
      await c1.read(workspaceProvider.notifier).flushDrafts();
      c1.dispose();

      final c2 = authedContainer(api, username: 'bob', drafts: drafts);
      await settle();
      expect(c2.read(workspaceProvider).drafts, isEmpty);
    });

    test('черновик очищается после подтверждённой отправки', () async {
      final api = FakeChatApi();
      api.messageHandlers.add((_, _, _) async => pageOf([1]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();

      ws.updateDraft('1@channel', 'привет');
      await ws.sendText('1@channel', 'привет', 'l1');
      expect(ws.draftOf('1@channel'), '');
      final view = ws.chatOf('1@channel');
      expect(view.outgoing.single.kind, OutgoingKind.sent);
      expect(view.outgoing.single.serverId, 1000);
    });

    test('новый текст, набранный во время отправки, сохраняется', () async {
      final api = FakeChatApi();
      final send = Completer<int>();
      api.sendHandler = (from, to, text) => send.future;
      api.messageHandlers.add((_, _, _) async => pageOf([1]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      ws.updateDraft('1@channel', 'первое');
      final sending = ws.sendText('1@channel', 'первое', 'l1');
      ws.updateDraft('1@channel', 'новый текст');
      send.complete(500);
      await sending;
      expect(ws.draftOf('1@channel'), 'новый текст');
      await ws.flushDrafts();
    });
  });

  group('отправка', () {
    test('ошибка сети сохраняет текст и показывает статус', () async {
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw indeterminate;
      api.messageHandlers.add((_, _, _) async => pageOf([1]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();

      await ws.sendText('1@channel', 'важное', 'l1');
      final view = ws.chatOf('1@channel');
      // Ответ потерян: сервер мог принять сообщение — ждём ручного повтора.
      expect(view.outgoing.single.kind, OutgoingKind.indeterminate);
      expect(view.outgoing.single.text, 'важное');
    });

    test('нет связи при отправке — сообщение остаётся в очереди', () async {
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw network;
      api.messageHandlers.add((_, _, _) async => pageOf([1]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      await ws.sendText('1@channel', 'офлайн', 'l1');
      final view = ws.chatOf('1@channel');
      expect(view.outgoing.single.kind, OutgoingKind.queued);
      expect(view.outgoing.single.canEdit, isTrue);
    });

    test('автоматического повтора нет — только ручной', () async {
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw indeterminate;
      api.messageHandlers.add((_, _, _) async => pageOf([]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      await ws.sendText('1@channel', 'раз', 'l1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(api.sentTexts.length, 1);

      api.sendHandler = (_, _, _) async => 777;
      await ws.retrySend('1@channel', 'l1');
      expect(api.sentTexts.length, 2);
      final view = ws.chatOf('1@channel');
      expect(view.outgoing.single.kind, OutgoingKind.sent);
      expect(view.outgoing.single.localId, 'l1');
      expect(view.outgoing.single.serverId, 777);
    });

    test('повторная попытка обновляет тот же элемент, а не добавляет копию', () async {
      final api = FakeChatApi();
      final first = Completer<int>();
      final second = Completer<int>();
      var n = 0;
      api.sendHandler = (_, _, _) {
        n++;
        return n == 1 ? first.future : second.future;
      };
      api.messageHandlers.add((_, _, _) async => pageOf([]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();

      // Двойное нажатие во время отправки не создаёт второй запрос.
      final p1 = ws.sendText('1@channel', 'текст', 'l1');
      final p2 = ws.sendText('1@channel', 'текст', 'l1');
      await settle();
      expect(api.sentTexts.length, 1);
      first.completeError(indeterminate);
      await Future.wait([p1, p2]);
      await settle();
      expect(ws.chatOf('1@channel').outgoing.length, 1);
      // Обрыв после начала отправки — результат неизвестен.
      expect(ws.chatOf('1@channel').outgoing.single.kind, OutgoingKind.indeterminate);

      // Не дожидаемся завершения: запрос ещё висит.
      unawaited(ws.retrySend('1@channel', 'l1'));
      await settle();
      expect(ws.chatOf('1@channel').outgoing.length, 1);
      second.complete(42);
      await settle();
      expect(ws.chatOf('1@channel').outgoing.length, 1);
      expect(ws.chatOf('1@channel').outgoing.single.kind, OutgoingKind.sent);
    });

    test('вернуть текст в редактор удаляет элемент и восстанавливает черновик', () async {
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw network;
      api.messageHandlers.add((_, _, _) async => pageOf([]));
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      await settle();
      await ws.sendText('1@channel', 'верни меня', 'l1');
      ws.returnToEditor('1@channel', 'l1');
      expect(ws.chatOf('1@channel').outgoing, isEmpty);
      expect(ws.draftOf('1@channel'), 'верни меня');
    });

    test('пустое сообщение не отправляется', () async {
      final api = FakeChatApi();
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.sendText('1@channel', '  \n\t ', 'l1');
      expect(api.sentTexts, isEmpty);
    });

    test('неподтверждённые элементы восстанавливаются после перезапуска', () async {
      final outgoing = MemoryOutgoingStorage();
      final api = FakeChatApi();
      api.sendHandler = (_, _, _) async => throw indeterminate;
      api.messageHandlers.add((_, _, _) async => pageOf([1]));
      final c1 = authedContainer(api, outgoing: outgoing);
      final ws1 = c1.read(workspaceProvider.notifier);
      await settle();
      ws1.openChat('1@channel');
      await settle();
      await ws1.sendText('1@channel', 'не дошло', 'l1');
      await ws1.flushOutgoing();
      c1.dispose();

      final api2 = FakeChatApi();
      api2.messageHandlers.add((_, _, _) async => pageOf([1]));
      final c2 = authedContainer(api2, outgoing: outgoing);
      final ws2 = c2.read(workspaceProvider.notifier);
      await settle();
      ws2.openChat('1@channel');
      await settle();
      final view = ws2.chatOf('1@channel');
      expect(view.outgoing.single.localId, 'l1');
      expect(view.outgoing.single.kind, OutgoingKind.indeterminate);
      expect(view.messages.map((m) => m.id), [1]);

      // Ручной повтор после перезапуска работает.
      api2.sendHandler = (_, _, _) async => 55;
      await ws2.retrySend('1@channel', 'l1');
      expect(ws2.chatOf('1@channel').outgoing.single.kind, OutgoingKind.sent);
      expect(ws2.chatOf('1@channel').outgoing.single.serverId, 55);
    });

    test('элемент «Отправляется» после перезапуска — «Не удалось подтвердить отправку»', () async {
      const raw = '{"localId":"l1","chat":"1@channel","text":"шло","kind":"sending"}';
      final msg = OutgoingMessage.fromStorageString(raw);
      expect(msg, isNotNull);
      expect(msg!.kind, OutgoingKind.indeterminate);
      expect(msg.text, 'шло');
    });
  });

  group('создание чата', () {
    test('нормализация имени канала', () {
      expect(WorkspaceNotifier.normalizeChannelName('my_chat'), 'my_chat');
      expect(WorkspaceNotifier.normalizeChannelName('  My-Chat@channel  '), 'My-Chat');
      expect(WorkspaceNotifier.normalizeChannelName(''), isNull);
      expect(WorkspaceNotifier.normalizeChannelName('@channel'), isNull);
      expect(WorkspaceNotifier.normalizeChannelName('два слова'), isNull);
      expect(WorkspaceNotifier.normalizeChannelName('a/b'), isNull);
    });

    test('создание отправляет стартовое сообщение и добавляет канал', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel'];
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();

      // После отправки сервер возвращает новый канал в /channels.
      api.channelsHandler = () async => ['1@channel', 'new_chat@channel'];
      final err = await ws.createChannel('new_chat');
      expect(err, isNull);
      expect(api.sentTexts, ['Канал создан']);
      expect(api.calls, contains('send:new_chat@channel'));
      expect(ws.state.channels, contains('new_chat@channel'));
    });

    test('недопустимое имя не отправляется', () async {
      final api = FakeChatApi();
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      final err = await ws.createChannel('плохое имя');
      expect(err?.kind, ApiErrorKind.request);
      expect(api.sentTexts, isEmpty);
    });

    test('существующий чат не создаётся повторно', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel'];
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      final err = await ws.createChannel('1');
      expect(err?.message, 'exists');
      expect(api.sentTexts, isEmpty);
    });

    test('ошибка сети при создании возвращается', () async {
      final api = FakeChatApi();
      api.channelsHandler = () async => ['1@channel'];
      api.sendHandler = (_, _, _) async => throw network;
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      await ws.loadChannels();
      final err = await ws.createChannel('new_chat');
      expect(err?.kind, ApiErrorKind.network);
      expect(ws.state.channels, ['1@channel']);
    });
  });

  group('выход', () {
    test('незавершённые запросы после выхода не возвращают данные', () async {
      final api = FakeChatApi();
      final slow = Completer<HistoryPage>();
      api.messageHandlers.add((_, _, _) => slow.future);
      final c = authedContainer(api);
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');
      ws.cancelRequests();
      slow.complete(pageOf([1, 2]));
      await settle();
      expect(ws.chatOf('1@channel').messages, isEmpty);
    });

    test('смена пользователя сбрасывает состояние и запросы', () async {
      final api = FakeChatApi();
      final slow = Completer<HistoryPage>();
      api.messageHandlers.add((_, _, _) => slow.future);
      final c = authedContainer(api, username: 'alice');
      final ws = c.read(workspaceProvider.notifier);
      await settle();
      ws.openChat('1@channel');

      // Имитируем новую сессию (другой пользователь): состояние
      // пересоздаётся, и ответ старого запроса не попадает в него.
      c.invalidate(sessionControllerProvider);
      await settle();
      expect(c.read(workspaceProvider).selectedChat, isNull);
      expect(c.read(workspaceProvider).chats, isEmpty);

      slow.complete(pageOf([9], prefix: 'old'));
      await settle();
      expect(c.read(workspaceProvider).chats, isEmpty);
    });
  });

  group('сессия', () {
    test('login: ошибка, затем успех; повторное нажатие не шлёт запрос', () async {
      final api = FakeChatApi();
      final auth = MemoryAuth();
      final c = authedContainer(
        api,
        drafts: MemoryDraftStorage(),
        outgoing: MemoryOutgoingStorage(),
      );
      c.dispose();
      final real = authedContainerWithSession(api, auth);
      final controller = real.read(sessionControllerProvider.notifier);
      await settle();
      expect(real.read(sessionControllerProvider), isA<SessionAnonymous>());

      api.loginHandler = (name, password) async => throw unauthorized;
      final err = await controller.login('u', 'bad');
      expect(err?.kind, ApiErrorKind.unauthorized);

      final completer = Completer<String>();
      api.loginHandler = (name, password) => completer.future;
      final f1 = controller.login('u', 'good');
      final f2 = controller.login('u', 'good');
      // bad + good: второй одновременный вызов ничего не отправил.
      expect(api.calls.where((e) => e == 'login:u').length, 2);
      completer.complete('tok');
      final results = await Future.wait([f1, f2]);
      expect(results, [null, null]);
      expect(real.read(sessionControllerProvider), isA<SessionAuthorized>());
      expect((await auth.read())?.token, 'tok');
    });

    test('logout очищает сохранённые данные, черновики и сообщения', () async {
      final api = FakeChatApi();
      final auth = MemoryAuth();
      final drafts = MemoryDraftStorage();
      final outgoing = MemoryOutgoingStorage();
      await drafts.saveDrafts('u', {'1@channel': 'draft'});
      await outgoing.save('u', {
        '1@channel': [
          OutgoingMessage(
            localId: 'l',
            chat: '1@channel',
            text: 'x',
            kind: OutgoingKind.failed,
          ),
        ],
      });
      final c = authedContainerWithSession(
        api,
        auth,
        drafts: drafts,
        outgoing: outgoing,
      );
      final controller = c.read(sessionControllerProvider.notifier);
      await settle();
      expect(await controller.login('u', 'p'), isNull);
      expect(api.loggedOut, isEmpty);

      await controller.logout();
      expect(c.read(sessionControllerProvider), isA<SessionAnonymous>());
      expect(await auth.read(), isNull);
      expect(await drafts.loadDrafts('u'), isEmpty);
      expect(await outgoing.load('u'), isEmpty);
      expect(api.loggedOut.length, 1);
    });

    test('одновременные 401 завершают сессию один раз', () async {
      final api = FakeChatApi();
      api.logoutHangs = true;
      final auth = MemoryAuth();
      final c = authedContainerWithSession(api, auth);
      final controller = c.read(sessionControllerProvider.notifier);
      await settle();
      await controller.login('u', 'p');
      expect(c.read(sessionControllerProvider), isA<SessionAuthorized>());

      final f1 = controller.expire();
      final f2 = controller.expire();
      final f3 = controller.expire();
      api.logoutCompleter.complete();
      await Future.wait([f1, f2, f3]);
      expect(c.read(sessionControllerProvider), isA<SessionAnonymous>());
      expect(api.loggedOut, isEmpty); // при 401 logout не вызывается
      expect(await auth.read(), isNull);
    });

    test('восстановление сессии: жив токен — входим, 401 — токен стирается', () async {
      final api = FakeChatApi();
      final auth = MemoryAuth(initial: const Credentials(username: 'u', token: 't'));
      api.probeHandler = (u, t) async => false;
      final c = authedContainerWithSession(api, auth);
      // Создаём SessionController, затем даём restore() завершиться.
      c.read(sessionControllerProvider);
      await settle();
      expect(c.read(sessionControllerProvider), isA<SessionAnonymous>());
      expect(await auth.read(), isNull);

      final api2 = FakeChatApi();
      final auth2 = MemoryAuth(initial: const Credentials(username: 'u', token: 't'));
      final c2 = authedContainerWithSession(api2, auth2);
      c2.read(sessionControllerProvider);
      await settle();
      expect(c2.read(sessionControllerProvider), isA<SessionAuthorized>());
    });

    test('сетевые ошибки при восстановлении не разлогинивают', () async {
      final api = FakeChatApi();
      final auth = MemoryAuth(initial: const Credentials(username: 'u', token: 't'));
      api.probeHandler = (u, t) async => throw network;
      final c = authedContainerWithSession(api, auth);
      c.read(sessionControllerProvider);
      await settle();
      expect(c.read(sessionControllerProvider), isA<SessionAuthorized>());
    });
  });
}

/// Контейнер с настоящим SessionController (для тестов входа/выхода).
