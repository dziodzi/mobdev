enum OutgoingStatus { sending, sent, unconfirmed }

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
    return ChatMessage(
      id: '${json['id']}',
      from: '${json['from'] ?? ''}',
      text: text,
      imageLink: imageLink,
    );
  }
}
