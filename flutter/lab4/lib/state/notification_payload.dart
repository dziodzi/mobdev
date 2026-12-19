/// Формат payload локального уведомления: `account|chat`.
///
/// По нему нажатие на уведомление открывает нужный канал (и после входа,
/// если сессия истекла).
String buildNotificationPayload(String account, String chat) =>
    '$account|$chat';

/// Разбор payload уведомления. Возвращает `null`, если формат неверен.
({String account, String chat})? parseNotificationPayload(String payload) {
  final sep = payload.indexOf('|');
  if (sep <= 0 || sep == payload.length - 1) return null;
  return (
    account: payload.substring(0, sep),
    chat: payload.substring(sep + 1),
  );
}

/// Системный канал уведомлений Android (один на приложение).
const String notificationsSystemChannelId = 'chat_messages';

/// Стабильный id уведомления для канала: одно уведомление на канал
/// (новое заменяет старое), разные каналы не перетирают друг друга.
int notificationIdFor(String chat) {
  // FNV-1a 32-bit, положительный int.
  var hash = 0x811c9dc5;
  for (final unit in chat.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}
