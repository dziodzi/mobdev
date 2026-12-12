enum OutgoingStatus { queued, sending, sent, unconfirmed }

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.from,
    this.text,
    this.imageLink,
    this.outgoing,
  });

  final String id;
  final String from;
  final String? text;
  final String? imageLink;
  final OutgoingStatus? outgoing;

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    String? text;
    String? imageLink;
    if (data is Map) {
      final textNode = data['Text'];
      if (textNode is Map && textNode['text'] is String) {
        text = textNode['text'] as String;
      }
      final imageNode = data['Image'];
      if (imageNode is Map && imageNode['link'] is String) {
        imageLink = imageNode['link'] as String;
      }
    }
    OutgoingStatus? outgoing;
    final rawOutgoing = json['outgoing'];
    if (rawOutgoing is String) {
      for (final item in OutgoingStatus.values) {
        if (item.name == rawOutgoing) {
          outgoing = item;
          break;
        }
      }
    }
    return ChatMessage(
      id: '${json['id']}',
      from: '${json['from'] ?? ''}',
      text: text ?? (json['text'] is String ? json['text'] as String : null),
      imageLink:
          imageLink ??
          (json['imageLink'] is String ? json['imageLink'] as String : null),
      outgoing: outgoing,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'from': from,
    if (text != null) 'text': text,
    if (imageLink != null) 'imageLink': imageLink,
    if (outgoing != null) 'outgoing': outgoing!.name,
    if (text != null)
      'data': {
        'Text': {'text': text},
      }
    else if (imageLink != null)
      'data': {
        'Image': {'link': imageLink},
      },
  };
}
