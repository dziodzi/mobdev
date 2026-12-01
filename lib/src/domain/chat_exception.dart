enum ChatErrorKind { credentials, offline, server, unauthorized }

class ChatException implements Exception {
  const ChatException(this.kind);

  final ChatErrorKind kind;
}
