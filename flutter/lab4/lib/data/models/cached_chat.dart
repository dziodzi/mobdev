import 'chat_message.dart';

/// Сохранённый (кэшированный) канал: страницы сообщений и служебные поля.
///
/// Страницы хранятся как единый отсортированный список подтверждённых
/// сообщений + флаг [hasMore] (есть ли на сервере ещё более старые) и
/// [oldestId] — самый старый известный id, с которого подгружались страницы.
/// При объединении с ответами сервера дубликаты убираются по id.
class CachedChat {
  const CachedChat({
    required this.chat,
    required this.messages,
    required this.hasMore,
    this.syncedAt,
  });

  final String chat;

  /// Сообщения по возрастанию id.
  final List<ChatMessage> messages;

  /// Есть ли на сервере ещё не загруженные старые сообщения.
  final bool hasMore;

  /// Когда канал последний раз успешно обновлялся с сервера.
  final DateTime? syncedAt;

  bool get isEmpty => messages.isEmpty;

  /// Самый старый загруженный id (или `null`).
  int? get oldestId => messages.isEmpty ? null : messages.first.id;

  /// Самый новый загруженный id (или `null`).
  int? get newestId => messages.isEmpty ? null : messages.last.id;

  CachedChat copyWith({
    List<ChatMessage>? messages,
    bool? hasMore,
    DateTime? syncedAt,
  }) => CachedChat(
    chat: chat,
    messages: messages ?? this.messages,
    hasMore: hasMore ?? this.hasMore,
    syncedAt: syncedAt ?? this.syncedAt,
  );

  Map<String, dynamic> toJson() => {
    'chat': chat,
    'hasMore': hasMore,
    if (syncedAt != null) 'syncedAt': syncedAt!.millisecondsSinceEpoch,
    'messages': [for (final m in messages) m.toJson()],
  };

  static CachedChat? fromJson(Object? json) {
    if (json is! Map) return null;
    final messages = <ChatMessage>[];
    final rawMessages = json['messages'];
    if (rawMessages is List) {
      for (final item in rawMessages) {
        if (item is Map) {
          messages.add(ChatMessage.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    messages.sort((a, b) => a.id.compareTo(b.id));
    final synced = json['syncedAt'];
    return CachedChat(
      chat: json['chat']?.toString() ?? '',
      messages: messages,
      hasMore: json['hasMore'] == true,
      syncedAt: synced is int
          ? DateTime.fromMillisecondsSinceEpoch(synced)
          : null,
    );
  }
}

/// Что ещё нужно хранить по каналу для счётчиков и прочтения.
class ChatReadState {
  const ChatReadState({
    required this.lastReadId,
    required this.lastKnownMaxId,
  });

  /// Максимальный id сообщения, которое пользователь видел в открытом чате
  /// и до которого дошёл (прочитанное).
  final int lastReadId;

  /// Максимальный известный id сообщения в канале (чтобы не учитывать
  /// старые сообщения при первой загрузке).
  final int lastKnownMaxId;

  Map<String, dynamic> toJson() => {
    'lastReadId': lastReadId,
    'lastKnownMaxId': lastKnownMaxId,
  };

  static ChatReadState fromJson(Object? json) {
    if (json is! Map) {
      return const ChatReadState(lastReadId: 0, lastKnownMaxId: 0);
    }
    return ChatReadState(
      lastReadId: int.tryParse(json['lastReadId']?.toString() ?? '') ?? 0,
      lastKnownMaxId:
          int.tryParse(json['lastKnownMaxId']?.toString() ?? '') ?? 0,
    );
  }
}
