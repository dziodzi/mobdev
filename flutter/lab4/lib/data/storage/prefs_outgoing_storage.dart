import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../state/models/outgoing_message.dart';
import 'outgoing_storage.dart';

/// Хранилище очереди исходящих в SharedPreferences.
class PrefsOutgoingStorage implements OutgoingStorage {
  PrefsOutgoingStorage(this._prefs);

  final SharedPreferences _prefs;

  static String _key(String user) => 'lab4.outgoing.$user';

  @override
  Future<Map<String, List<OutgoingMessage>>> load(String user) async {
    final raw = _prefs.getString(_key(user));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, List<OutgoingMessage>>{};
      decoded.forEach((chat, list) {
        if (list is! List) return;
        final items = <OutgoingMessage>[];
        for (final entry in list) {
          final msg = OutgoingMessage.fromStorageString(entry.toString());
          // «Отправляется» после перезапуска уже не выполняется — это
          // неопределённый результат, он хранится как indeterminate.
          if (msg != null && !msg.isSent) items.add(msg);
        }
        if (items.isNotEmpty) result[chat.toString()] = items;
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> save(
    String user,
    Map<String, List<OutgoingMessage>> outgoing,
  ) async {
    final payload = <String, List<String>>{};
    outgoing.forEach((chat, items) {
      final rest = items.where((m) => !m.isSent);
      if (rest.isNotEmpty) {
        payload[chat] = rest.map((m) => m.toStorageString()).toList();
      }
    });
    if (payload.isEmpty) {
      await _prefs.remove(_key(user));
    } else {
      await _prefs.setString(_key(user), jsonEncode(payload));
    }
  }

  @override
  Future<void> clearUser(String user) async {
    await _prefs.remove(_key(user));
  }
}
