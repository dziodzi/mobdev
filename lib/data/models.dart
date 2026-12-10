enum FailureKind { credentials, network, server, unauthorized }

class ApiFailure implements Exception {
  final FailureKind kind;
  const ApiFailure(this.kind);
}

class ChatMessage {
  final String id;
  final String from;
  final String to;
  final String? text;
  final String? imagePath;
  final DateTime time;

  const ChatMessage({
    required this.id,
    required this.from,
    required this.to,
    required this.text,
    required this.imagePath,
    required this.time,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final data = json['data'] as Map<String, dynamic>? ?? {};
    final textData = data['Text'];
    final imageData = data['Image'];
    final rawTime = int.tryParse('${json['time'] ?? 0}') ?? 0;
    return ChatMessage(
      id: '${json['id']}',
      from: '${json['from'] ?? ''}',
      to: '${json['to'] ?? ''}',
      text: textData is Map ? '${textData['text'] ?? ''}' : null,
      imagePath: imageData is Map ? '${imageData['link'] ?? ''}' : null,
      time: DateTime.fromMillisecondsSinceEpoch(rawTime),
    );
  }
}

enum DeliveryStatus { sending, sent, unconfirmed }

class OutgoingMessage {
  final String localId;
  final String text;
  final DeliveryStatus status;
  final String? serverId;
  const OutgoingMessage(this.localId, this.text, this.status, [this.serverId]);
  OutgoingMessage withStatus(DeliveryStatus newStatus, [String? id]) =>
      OutgoingMessage(localId, text, newStatus, id ?? serverId);
}
