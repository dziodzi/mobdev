import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Состояние прочтения/непрочитанного и настройки уведомлений одного канала.
class ChannelNotificationState {
  const ChannelNotificationState({
    this.lastReadId = 0,
    this.unread = 0,
    this.muted = false,
    this.lastNotifiedId = 0,
    this.synced = false,
  });

  /// Канал уже синхронизировался с сервером хотя бы раз (базовая линия
  /// установлена). До этого момента сообщения считаются «старой историей»
  /// и не уведомляют / не увеличивают счётчик.
  final bool synced;

  /// Максимальный id сообщения, которое пользователь видел, дойдя до конца
  /// загруженной переписки в открытом канале.
  final int lastReadId;

  /// Счётчик новых сообщений, которые приложение уже получило, а
  /// пользователь ещё не прочитал.
  final int unread;

  /// Уведомления по каналу отключены (счётчик продолжает работать).
  final bool muted;

  /// Максимальный id, о котором пользователю уже показали уведомление.
  /// Повторная загрузка тех же сообщений не создаёт новых уведомлений.
  final int lastNotifiedId;

  bool get isMuted => muted;

  ChannelNotificationState copyWith({
    int? lastReadId,
    int? unread,
    bool? muted,
    int? lastNotifiedId,
    bool? synced,
  }) => ChannelNotificationState(
    lastReadId: lastReadId ?? this.lastReadId,
    unread: unread ?? this.unread,
    muted: muted ?? this.muted,
    lastNotifiedId: lastNotifiedId ?? this.lastNotifiedId,
    synced: synced ?? this.synced,
  );

  Map<String, dynamic> toJson() => {
    'lastReadId': lastReadId,
    'unread': unread,
    'muted': muted,
    'lastNotifiedId': lastNotifiedId,
    'synced': synced,
  };

  static ChannelNotificationState fromJson(Object? json) {
    if (json is! Map) return const ChannelNotificationState();
    return ChannelNotificationState(
      lastReadId: int.tryParse(json['lastReadId']?.toString() ?? '') ?? 0,
      unread: int.tryParse(json['unread']?.toString() ?? '') ?? 0,
      muted: json['muted'] == true,
      lastNotifiedId:
          int.tryParse(json['lastNotifiedId']?.toString() ?? '') ?? 0,
      synced: json['synced'] == true,
    );
  }
}

/// Хранилище состояния прочтения, счётчиков и тихого режима по каналам.
///
/// Разделено по аккаунтам: `lab4.notifications.<user>` — JSON-объект
/// `{chat: ChannelNotificationState}`. При явном выходе `clearUser` удаляет.
abstract interface class NotificationStore {
  Future<Map<String, ChannelNotificationState>> load(String account);
  Future<void> save(
    String account,
    Map<String, ChannelNotificationState> states,
  );
  Future<void> clearUser(String account);
}

/// Реализация поверх SharedPreferences.
class PrefsNotificationStore implements NotificationStore {
  PrefsNotificationStore(this._prefs);

  final SharedPreferences _prefs;

  static String _key(String account) => 'lab4.notifications.$account';

  @override
  Future<Map<String, ChannelNotificationState>> load(String account) async {
    final raw = _prefs.getString(_key(account));
    if (raw == null || raw.isEmpty) return {};
    return decode(raw);
  }

  @override
  Future<void> save(
    String account,
    Map<String, ChannelNotificationState> states,
  ) async {
    if (states.isEmpty) {
      await _prefs.remove(_key(account));
    } else {
      await _prefs.setString(_key(account), encode(states));
    }
  }

  @override
  Future<void> clearUser(String account) async {
    await _prefs.remove(_key(account));
  }

  static String encode(Map<String, ChannelNotificationState> states) {
    return jsonEncode({
      for (final e in states.entries) e.key: e.value.toJson(),
    });
  }

  static Map<String, ChannelNotificationState> decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          e.key.toString(): ChannelNotificationState.fromJson(e.value),
      };
    } catch (_) {
      return {};
    }
  }
}

/// Хранилище в памяти (для тестов).
class MemoryNotificationStore implements NotificationStore {
  final Map<String, Map<String, ChannelNotificationState>> _store = {};

  @override
  Future<Map<String, ChannelNotificationState>> load(String account) async =>
      Map<String, ChannelNotificationState>.of(_store[account] ?? const {});

  @override
  Future<void> save(
    String account,
    Map<String, ChannelNotificationState> states,
  ) async {
    if (states.isEmpty) {
      _store.remove(account);
    } else {
      _store[account] = Map<String, ChannelNotificationState>.of(states);
    }
  }

  @override
  Future<void> clearUser(String account) async {
    _store.remove(account);
  }
}
