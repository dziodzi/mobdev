import '../domain/chat_message.dart';

class MessagePage {
  const MessagePage({required this.messages, required this.hasMore});

  final List<ChatMessage> messages;
  final bool hasMore;
}

abstract class ChatGateway {
  Future<String> login(String name, String password);

  Future<void> logout(String token);

  Future<List<String>> channels(String token);

  Future<MessagePage> messages(
    String token,
    String channel, {
    String? beforeId,
  });

  Future<String> send(String token, String channel, String from, String text);
}
