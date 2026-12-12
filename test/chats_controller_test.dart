import 'dart:async';

import 'package:channel_chat/src/data/chat_gateway.dart';
import 'package:channel_chat/src/domain/chat_exception.dart';
import 'package:channel_chat/src/domain/chat_message.dart';
import 'package:channel_chat/src/presentation/chats_controller.dart';
import 'package:channel_chat/src/presentation/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeChatGateway gateway;
  late MemoryDraftStore drafts;
  late MemoryAccountStore account;
  late FakeLocalNotifier notifier;
  late SessionController session;
  late ChatsController chats;

  setUp(() async {
    gateway = FakeChatGateway();
    drafts = MemoryDraftStore();
    account = MemoryAccountStore();
    notifier = FakeLocalNotifier();
    session = await loggedInSession(
      gateway: gateway,
      drafts: drafts,
      account: account,
      notifier: notifier,
    );
    chats = buildChats(
      session: session,
      gateway: gateway,
      drafts: drafts,
      account: account,
      notifier: notifier,
    );
  });

  tearDown(() {
    chats.dispose();
    session.dispose();
  });

  test('повторный старт не запрашивает каналы снова', () async {
    await chats.start();
    await chats.start();
    expect(gateway.channelsCount, greaterThanOrEqualTo(1));
    expect(chats.channels, ['1@channel']);
  });

  test('страницы склеиваются без дублей', () async {
    gateway.messagesHandler = (channel, beforeId) async {
      if (beforeId == null) {
        return MessagePage(
          messages: [for (var id = 21; id <= 40; id++) message('$id', 'n$id')],
          hasMore: true,
        );
      }
      return MessagePage(
        messages: [
          message('21', 'dup'),
          for (var id = 1; id <= 20; id++) message('$id', 'o$id'),
        ],
        hasMore: false,
      );
    };

    await chats.select('1@channel');
    await chats.loadOlder('1@channel');

    final ids = chats.threadFor('1@channel')!.messages.map((item) => item.id);
    expect(ids, [for (var id = 1; id <= 40; id++) '$id']);
    expect(chats.threadFor('1@channel')!.hasOlder, isFalse);
  });

  test('устаревший ответ не затирает более новый', () async {
    final first = Completer<MessagePage>();
    final second = Completer<MessagePage>();
    var calls = 0;
    gateway.messagesHandler = (_, _) {
      calls++;
      return calls == 1 ? first.future : second.future;
    };

    final older = chats.loadLatest('1@channel');
    final newer = chats.loadLatest('1@channel');
    second.complete(
      MessagePage(messages: [message('2', 'новое')], hasMore: false),
    );
    await newer;
    first.complete(
      MessagePage(messages: [message('1', 'старое')], hasMore: false),
    );
    await older;

    expect(chats.threadFor('1@channel')!.messages.map((item) => item.id), [
      '2',
    ]);
  });

  test('ответы разных каналов не подменяют друг друга', () async {
    final first = Completer<MessagePage>();
    final second = Completer<MessagePage>();
    gateway.messagesHandler = (channel, _) {
      return channel == 'a@channel' ? first.future : second.future;
    };

    final loadA = chats.loadLatest('a@channel');
    final loadB = chats.loadLatest('b@channel');
    second.complete(MessagePage(messages: [message('1', 'б')], hasMore: false));
    first.complete(MessagePage(messages: [message('2', 'а')], hasMore: false));
    await Future.wait([loadA, loadB]);

    expect(chats.threadFor('b@channel')!.messages.single.text, 'б');
    expect(chats.threadFor('a@channel')!.messages.single.text, 'а');
  });

  test('пустой текст не отправляется', () async {
    await chats.select('1@channel');
    chats.threadFor('1@channel')!.input.text = ' \n\t ';
    await chats.send('1@channel');
    expect(gateway.sendCount, 0);
    expect(chats.threadFor('1@channel')!.messages, isEmpty);
  });

  test('новый текст во время отправки остаётся черновиком', () async {
    final gate = Completer<String>();
    gateway.sendHandler = (_, _) => gate.future;
    gateway.messagesHandler = (_, _) async =>
        MessagePage(messages: [message('55', 'hello')], hasMore: false);
    await chats.select('1@channel');
    final thread = chats.threadFor('1@channel')!;
    gateway.messagesHandler = (_, _) async =>
        MessagePage(messages: [message('55', 'hello')], hasMore: false);
    thread.input.text = 'hello';
    final pending = chats.send('1@channel');
    thread.input.text = 'hello more';
    gate.complete('55');
    await pending;
    await thread.draftChain;

    expect(thread.input.text, 'hello more');
    expect(await drafts.read('ann', '1@channel'), 'hello more');
    expect(thread.messages.map((item) => item.id), ['55']);
    expect(thread.messages.single.outgoing, isNull);
  });

  test('офлайн оставляет сообщение в очереди', () async {
    gateway.sendError = const ChatException(ChatErrorKind.offline);
    await chats.select('1@channel');
    final thread = chats.threadFor('1@channel')!;
    thread.input.text = 'keep me';
    await chats.send('1@channel');

    final failed = thread.messages.single;
    expect(failed.outgoing, OutgoingStatus.queued);
    expect(failed.text, 'keep me');

    thread.input.text = '';
    chats.returnToEditor('1@channel', failed.id);
    expect(thread.input.text, 'keep me');
    expect(thread.messages, isEmpty);
  });

  test('неподтверждённая отправка остаётся тем же сообщением', () async {
    gateway.sendError = const ChatException(ChatErrorKind.server);
    await chats.select('1@channel');
    final thread = chats.threadFor('1@channel')!;
    thread.input.text = 'keep me';
    await chats.send('1@channel');

    final failed = thread.messages.single;
    expect(failed.outgoing, OutgoingStatus.unconfirmed);
    expect(failed.text, 'keep me');

    thread.input.text = 'новый';
    chats.returnToEditor('1@channel', failed.id);
    expect(thread.input.text, 'новый');
    expect(thread.messages, hasLength(1));

    thread.input.text = '';
    chats.returnToEditor('1@channel', failed.id);
    expect(thread.input.text, 'keep me');
    expect(thread.messages, isEmpty);

    thread.input.text = 'keep me';
    await chats.send('1@channel');
    final again = thread.messages.single;
    gateway.sendError = null;
    gateway.nextSendId = '70';
    gateway.messagesHandler = (_, _) async =>
        MessagePage(messages: [message('70', 'keep me')], hasMore: false);
    await chats.retrySend('1@channel', again.id);

    expect(thread.messages.map((item) => item.id), ['70']);
    expect(gateway.sendCount, 3);
  });

  test('если история после успеха не обновилась, сообщение остаётся', () async {
    var sent = false;
    gateway.sendHandler = (_, _) async {
      sent = true;
      return '9';
    };
    gateway.messagesHandler = (_, _) async {
      if (sent) throw const ChatException(ChatErrorKind.server);
      return const MessagePage(messages: [], hasMore: false);
    };
    await chats.select('1@channel');
    chats.threadFor('1@channel')!.input.text = 'привет';
    await chats.send('1@channel');

    final kept = chats.threadFor('1@channel')!.messages.single;
    expect(kept.id, '9');
    expect(kept.outgoing, OutgoingStatus.sent);
  });

  test('параллельные 401 завершают сессию один раз', () async {
    final channelsGate = Completer<List<String>>();
    final messagesGate = Completer<MessagePage>();
    gateway.channelsHandler = () => channelsGate.future;
    gateway.messagesHandler = (_, _) => messagesGate.future;
    final channels = chats.refreshChannels();
    final messages = chats.loadLatest('1@channel');
    channelsGate.completeError(const ChatException(ChatErrorKind.unauthorized));
    messagesGate.completeError(const ChatException(ChatErrorKind.unauthorized));
    await channels;
    await messages;
    await Future<void>.delayed(Duration.zero);

    expect(session.user, isNull);
    expect(session.epoch, 1);
    expect(drafts.clearCount, 1);
  });

  test('кэш переживает пересоздание контроллера', () async {
    gateway.messagesHandler = (_, _) async => MessagePage(
      messages: [message('5', 'кэш', from: 'bob')],
      hasMore: false,
    );
    await chats.select('1@channel');
    expect(account.threads.isNotEmpty, isTrue);
    chats.dispose();

    gateway.messagesHandler = (_, _) async {
      throw const ChatException(ChatErrorKind.offline);
    };
    chats = buildChats(
      session: session,
      gateway: gateway,
      drafts: drafts,
      account: account,
      notifier: notifier,
    );
    await chats.start();
    await chats.select('1@channel');
    expect(chats.threadFor('1@channel')!.messages.single.text, 'кэш');
    expect(chats.threadFor('1@channel')!.hasCache, isTrue);
  });

  test('непрочитанные считаются и сбрасываются у дна', () async {
    gateway.messagesHandler = (_, _) async => MessagePage(
      messages: [
        message('1', 'старое', from: 'bob'),
        message('2', 'новое', from: 'bob'),
      ],
      hasMore: false,
    );
    await chats.select('1@channel');
    chats.setAtBottom('1@channel', true);
    await chats.jumpToLatest('1@channel');
    expect(chats.threadFor('1@channel')!.unreadCount, 0);

    await chats.select(null);
    gateway.messagesHandler = (_, _) async => MessagePage(
      messages: [
        message('1', 'старое', from: 'bob'),
        message('2', 'новое', from: 'bob'),
        message('3', 'ещё', from: 'bob'),
      ],
      hasMore: false,
    );
    await chats.loadLatest('1@channel', fromPoll: true);
    expect(chats.threadFor('1@channel')!.unreadCount, 1);
  });

  test('mute не шлёт уведомление, счётчик жив', () async {
    gateway.channelList = const ['a@channel', 'b@channel'];
    gateway.messagesHandler = (channel, _) async {
      if (channel == 'a@channel') {
        return MessagePage(
          messages: [message('1', 'a', from: 'bob')],
          hasMore: false,
        );
      }
      return MessagePage(
        messages: [message('10', 'b', from: 'bob')],
        hasMore: false,
      );
    };
    await chats.start();
    await chats.select('a@channel');
    await chats.jumpToLatest('a@channel');
    await chats.select(null);
    await chats.setMuted('b@channel', true);

    gateway.messagesHandler = (channel, _) async {
      if (channel == 'b@channel') {
        return MessagePage(
          messages: [
            message('10', 'b', from: 'bob'),
            message('11', 'b2', from: 'bob'),
          ],
          hasMore: false,
        );
      }
      return MessagePage(
        messages: [message('1', 'a', from: 'bob')],
        hasMore: false,
      );
    };
    await chats.pollNow();
    expect(notifier.shown, isEmpty);
    expect(chats.threadFor('b@channel')!.unreadCount, greaterThan(0));
  });

  test('очередь шлёт по одному и unconfirmed блокирует канал', () async {
    final gate = Completer<String>();
    var startedSecond = false;
    gateway.sendHandler = (_, text) {
      if (text == 'first') return gate.future;
      startedSecond = true;
      return Future.value('202');
    };
    await chats.select('1@channel');
    final thread = chats.threadFor('1@channel')!;
    thread.input.text = 'first';
    final first = chats.send('1@channel');
    await Future<void>.delayed(Duration.zero);
    thread.input.text = 'second';
    await chats.send('1@channel');
    expect(gateway.sendCount, 1);
    expect(startedSecond, isFalse);
    gate.completeError(const ChatException(ChatErrorKind.server));
    await first;
    expect(startedSecond, isFalse);
    expect(
      thread.messages.map((item) => item.outgoing),
      [OutgoingStatus.unconfirmed, OutgoingStatus.queued],
    );
    expect(gateway.sendCount, 1);
  });
}
