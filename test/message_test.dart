import 'package:channel_chat/src/domain/chat_message.dart';
import 'package:channel_chat/src/data/chat_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('числовой id, текст и картинка разбираются из json', () {
    final message = ChatMessage.fromJson({
      'id': 12,
      'from': 'tool',
      'data': {
        'Image': {'link': 'tool/tmp/scala-spiral.png'},
      },
    });
    final text = ChatMessage.fromJson({
      'id': '13',
      'from': 'ann',
      'data': {
        'Text': {'text': 'привет'},
      },
    });

    expect(message.id, '12');
    expect(message.imageLink, 'tool/tmp/scala-spiral.png');
    expect(message.text, isNull);
    expect(text.text, 'привет');
  });

  test('слэши в ссылке картинки остаются путём', () {
    expect(
      chatMediaUrl('thumb', 'tool/tmp/a b.png'),
      'https://faerytea.name/thumb/tool/tmp/a%20b.png',
    );
  });
}
