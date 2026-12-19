import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Vault {
  final String key;
  Vault(this.key);
  static const storage = FlutterSecureStorage();
  Future<void> _tail = Future.value();
  Future<Map<String, dynamic>?> read() async {
    await _tail;
    return jsonDecode(await storage.read(key: key) ?? 'null');
  }

  // Serialize writes so a slow draft save cannot undo logout.
  Future<void> write(Map<String, dynamic>? value) {
    final data = value == null ? null : jsonEncode(value);
    final operation = _tail.then((_) => storage.write(key: key, value: data));
    _tail = operation.catchError((Object _) {});
    return operation;
  }
}
