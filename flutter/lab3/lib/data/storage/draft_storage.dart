import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Локальное хранилище черновиков, разделённое по пользователям.
///
/// При выходе данные текущего пользователя удаляются.
abstract interface class DraftStorage {
  Future<Map<String, String>> loadDrafts(String user);
  Future<void> saveDrafts(String user, Map<String, String> drafts);
  Future<void> clearUser(String user);
}

/// Реализация поверх SharedPreferences. Значения хранятся как JSON-объект
/// (UTF-8), поэтому текст черновика может содержать что угодно.
class PrefsDraftStorage implements DraftStorage {
  PrefsDraftStorage(this._prefs);

  final SharedPreferences _prefs;

  static String _draftsKey(String user) => 'lab3.drafts.$user';

  @override
  Future<Map<String, String>> loadDrafts(String user) async {
    final raw = _prefs.getString(_draftsKey(user));
    if (raw == null || raw.isEmpty) return {};
    return decodeDrafts(raw);
  }

  @override
  Future<void> saveDrafts(String user, Map<String, String> drafts) async {
    if (drafts.isEmpty) {
      await _prefs.remove(_draftsKey(user));
    } else {
      await _prefs.setString(_draftsKey(user), encodeDrafts(drafts));
    }
  }

  @override
  Future<void> clearUser(String user) async {
    await _prefs.remove(_draftsKey(user));
  }

  /// JSON-объект `{chat: text}`.
  static String encodeDrafts(Map<String, String> drafts) {
    final clean = <String, String>{};
    drafts.forEach((key, value) {
      if (value.trim().isNotEmpty) clean[key] = value;
    });
    return jsonEncode(clean);
  }

  static Map<String, String> decodeDrafts(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((key, value) => MapEntry(key.toString(), value.toString()));
    } catch (_) {
      return {};
    }
  }
}

/// Хранилище черновиков в памяти (для тестов и превью).
class MemoryDraftStorage implements DraftStorage {
  final Map<String, Map<String, String>> _store = {};

  @override
  Future<Map<String, String>> loadDrafts(String user) async =>
      Map<String, String>.of(_store[user] ?? const {});

  @override
  Future<void> saveDrafts(String user, Map<String, String> drafts) async {
    final clean = <String, String>{};
    drafts.forEach((key, value) {
      if (value.trim().isNotEmpty) clean[key] = value;
    });
    if (clean.isEmpty) {
      _store.remove(user);
    } else {
      _store[user] = clean;
    }
  }

  @override
  Future<void> clearUser(String user) async {
    _store.remove(user);
  }
}
