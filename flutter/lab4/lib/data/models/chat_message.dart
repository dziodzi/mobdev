/// Типизированные модели ответов сервера.
library;

export 'api_error.dart';

/// Сообщение из канала или личной переписки.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.from,
    required this.to,
    required this.time,
    this.text,
    this.imageLink,
  });

  final int id;
  final String from;
  final String to;
  final DateTime time;
  final String? text;
  final String? imageLink;

  bool get isImage => imageLink != null;

  /// Ключ элемента: серверный id.
  String get key => 'srv:$id';

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final id = _asInt(json['id']) ?? 0;
    final data = json['data'];
    String? text;
    String? link;
    if (data is Map) {
      final t = data['Text'];
      if (t is Map) text = t['text']?.toString();
      final img = data['Image'];
      if (img is Map) link = img['link']?.toString();
    }
    final millis = _asInt(json['time']) ?? 0;
    return ChatMessage(
      id: id,
      from: (json['from'] ?? '').toString(),
      to: (json['to'] ?? '').toString(),
      // Сервер отдаёт миллисекунды, но некоторые записи — секунды.
      time: DateTime.fromMillisecondsSinceEpoch(
        millis < 100000000000 ? millis * 1000 : millis,
      ),
      text: text,
      imageLink: (link == null || link.isEmpty) ? null : link,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': from,
    'to': to,
    'time': time.millisecondsSinceEpoch,
    'data': {
      if (imageLink != null)
        'Image': {'link': imageLink}
      else if (text != null)
        'Text': {'text': text},
    },
  };
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

/// Страница истории сообщений.
class HistoryPage {
  const HistoryPage({required this.messages, required this.hasMore});

  final List<ChatMessage> messages;

  /// Есть ли ещё более старые сообщения (сервер вернул полную страницу).
  final bool hasMore;
}
