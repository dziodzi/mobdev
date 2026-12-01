import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'session_store.dart';

class SecureSessionStore implements SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<StoredSession?> read() async {
    final token = await _storage.read(key: 'token');
    final user = await _storage.read(key: 'user');
    if (token == null || token.isEmpty || user == null || user.isEmpty) {
      return null;
    }
    return StoredSession(token: token, user: user);
  }

  @override
  Future<void> write({required String token, required String user}) async {
    await _storage.write(key: 'token', value: token);
    await _storage.write(key: 'user', value: user);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: 'token');
    await _storage.delete(key: 'user');
  }
}
