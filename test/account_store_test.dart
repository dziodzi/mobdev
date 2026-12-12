import 'package:channel_chat/src/data/account_store.dart';
import 'package:channel_chat/src/domain/chat_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('кэш и очередь привязаны к пользователю', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferencesAccountStore(await SharedPreferences.getInstance());

    await store.writeChannels('ann', const ['1@channel']);
    await store.writeThread(
      'ann',
      '1@channel',
      CachedThread(
        messages: const [
          ChatMessage(id: '1', from: 'bob', text: 'привет'),
        ],
        hasOlder: false,
      ),
    );
    await store.writeQueue('ann', [
      const QueuedOutgoing(
        id: 'local-1',
        channel: '1@channel',
        text: 'очередь',
        status: OutgoingStatus.queued,
      ),
    ]);
    await store.writeChannels('bob', const ['other@channel']);

    expect(await store.readChannels('ann'), ['1@channel']);
    expect((await store.readThread('ann', '1@channel'))!.messages.single.text, 'привет');
    expect((await store.readQueue('ann')).single.text, 'очередь');

    await store.clearUser('ann');

    expect(await store.readChannels('ann'), isNull);
    expect(await store.readThread('ann', '1@channel'), isNull);
    expect(await store.readQueue('ann'), isEmpty);
    expect(await store.readChannels('bob'), ['other@channel']);
  });
}
