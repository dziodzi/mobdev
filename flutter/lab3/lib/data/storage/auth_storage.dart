import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Учётные данные, необходимые для восстановления сессии.
class Credentials {
  const Credentials({required this.username, required this.token});

  final String username;
  final String token;
}

/// Где хранятся секреты авторизации.
abstract interface class AuthStorage {
  Future<Credentials?> read();
  Future<void> save(Credentials credentials);
  Future<void> clear();
}

/// Хранение токена и логина в защищённом хранилище платформы
/// (Android Keystore через flutter_secure_storage).
///
/// Пароль не сохраняется: токен живёт до рестарта сервера, и при его
/// истечении приложение попросит войти снова.
class SecureAuthStorage implements AuthStorage {
  SecureAuthStorage([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(),
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  final FlutterSecureStorage _storage;

  static const _keyUsername = 'lab3.auth.username';
  static const _keyToken = 'lab3.auth.token';

  @override
  Future<Credentials?> read() async {
    final username = await _storage.read(key: _keyUsername);
    final token = await _storage.read(key: _keyToken);
    if (username == null || token == null) return null;
    if (username.isEmpty || token.isEmpty) return null;
    return Credentials(username: username, token: token);
  }

  @override
  Future<void> save(Credentials credentials) async {
    await _storage.write(key: _keyUsername, value: credentials.username);
    await _storage.write(key: _keyToken, value: credentials.token);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: _keyUsername);
    await _storage.delete(key: _keyToken);
  }
}

/// Кодирование токена для передачи в query WebSocket.
String encodeTokenQuery(String token) => Uri.encodeQueryComponent(token);

/// Декодирование — используется в тестах и диагностике.
String decodeTokenQuery(String raw) => Uri.decodeQueryComponent(raw);

/// Сериализация для журнала (без секретов).
String describeCredentials(Credentials c) => jsonEncode({
  'hasToken': c.token.isNotEmpty,
  'username': c.username,
});
