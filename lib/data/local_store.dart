import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class LocalStore {
  final FlutterSecureStorage secure;
  LocalStore(this.secure);

  Future<(String, String)?> readSession() async {
    final user = await secure.read(key: 'username');
    final token = await secure.read(key: 'token');
    if (user == null || token == null || token.isEmpty) return null;
    return (user, token);
  }

  Future<void> saveSession(String user, String token) async {
    await secure.write(key: 'username', value: user);
    await secure.write(key: 'token', value: token);
  }

  Future<void> clearSession() async {
    await secure.delete(key: 'username');
    await secure.delete(key: 'token');
  }

  Future<Map<String, String>> readDrafts(String user) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('drafts:$user');
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>).map(
        (key, value) => MapEntry(key, value.toString()),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveDrafts(String user, Map<String, String> drafts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('drafts:$user', jsonEncode(drafts));
  }

  Future<void> clearDrafts(String user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('drafts:$user');
  }

  Future<Map<String, List<OutgoingMessage>>> readOutbox(String user) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('outbox:$user');
    if (raw == null) return {};
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      return data.map(
        (channel, items) => MapEntry(
          channel,
          (items as List).map((value) {
            final item = value as Map<String, dynamic>;
            return OutgoingMessage(
              item['localId'] as String,
              item['text'] as String,
              DeliveryStatus.unconfirmed,
            );
          }).toList(),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveOutbox(
    String user,
    Map<String, List<OutgoingMessage>> outbox,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final data = outbox.map(
      (channel, items) => MapEntry(
        channel,
        items
            .map((item) => {'localId': item.localId, 'text': item.text})
            .toList(),
      ),
    );
    await prefs.setString('outbox:$user', jsonEncode(data));
  }

  Future<void> clearOutbox(String user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('outbox:$user');
  }
}
