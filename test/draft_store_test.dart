import 'package:channel_chat/src/data/draft_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('черновики разных пользователей не смешиваются', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferencesDraftStore(await SharedPreferences.getInstance());

    await store.write('ann', '1@channel', 'привет');
    await store.write('bob', '1@channel', 'чужое');
    await store.write('ann', 'a b@channel', 'второй');

    expect(await store.read('ann', '1@channel'), 'привет');
    expect(await store.read('bob', '1@channel'), 'чужое');

    await store.clearUser('ann');

    expect(await store.read('ann', '1@channel'), isNull);
    expect(await store.read('ann', 'a b@channel'), isNull);
    expect(await store.read('bob', '1@channel'), 'чужое');

    await store.write('ann', '1@channel', 'снова');
    expect(await store.read('ann', '1@channel'), 'снова');
  });
}
