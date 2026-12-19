import '../../state/models/outgoing_message.dart';

/// Хранилище очереди исходящих сообщений, переживающее перезапуск.
///
/// Разделено по аккаунтам: у каждого аккаунта своя очередь
/// (`Map<chat, List<OutgoingMessage>>`). Сохраняются все элементы, ещё не
/// подтверждённые сервером: в очереди, «Отправляется», «Не удалось
/// подтвердить отправку» и отклонённые сервером.
abstract interface class OutgoingStorage {
  Future<Map<String, List<OutgoingMessage>>> load(String account);
  Future<void> save(
    String account,
    Map<String, List<OutgoingMessage>> outgoing,
  );
  Future<void> clearUser(String account);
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
        if (e.value.any((m) => !m.isSent))
          e.key: e.value.where((m) => !m.isSent).toList(),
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
