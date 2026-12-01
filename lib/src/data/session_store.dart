class StoredSession {
  const StoredSession({required this.token, required this.user});

  final String token;
  final String user;
}

abstract class SessionStore {
  Future<StoredSession?> read();

  Future<void> write({required String token, required String user});

  Future<void> clear();
}
