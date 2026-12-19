import '../models/chat_message.dart';

/// Абстракция WebSocket (для тестов и подмены).
abstract interface class ChatSocket {
  Stream<ChatSocketEvent> get events;

  void connect({
    required String baseWsUrl,
    required String username,
    required String token,
  });

  void sendTyping(String chat);

  void sendEndTyping();

  void dispose();
}

/// События WebSocket.
sealed class ChatSocketEvent {
  const ChatSocketEvent();
}

class NewMessageEvent extends ChatSocketEvent {
  const NewMessageEvent(this.message);
  final ChatMessage message;
}

class ConnectionStateEvent extends ChatSocketEvent {
  const ConnectionStateEvent(this.connected);
  final bool connected;
}
