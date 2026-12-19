import '../../state/models/outgoing_message.dart';

/// Хранилище неотправленных/неподтверждённых сообщений, переживающее
/// перезапуск. Разделено по пользователям.
abstract interface class OutgoingStorage {
  Future<Map<String, List<OutgoingMessage>>> load(String user);
  Future<void> save(String user, Map<String, List<OutgoingMessage>> outgoing);
  Future<void> clearUser(String user);
}

/// Реализация в памяти (для тестов).
class MemoryOutgoingStorage implements OutgoingStorage {
  final Map<String, Map<String, List<OutgoingMessage>>> _store = {};

  @override
  Future<Map<String, List<OutgoingMessage>>> load(String user) async {
    final data = _store[user] ?? const {};
    return {
      for (final e in data.entries) e.key: List<OutgoingMessage>.of(e.value),
    };
  }

  @override
  Future<void> save(
    String user,
    Map<String, List<OutgoingMessage>> outgoing,
  ) async {
    final clean = <String, List<OutgoingMessage>>{
      for (final e in outgoing.entries)
        if (e.value.any((m) => m.kind != OutgoingKind.sent))
          e.key: e.value.where((m) => m.kind != OutgoingKind.sent).toList(),
    };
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
