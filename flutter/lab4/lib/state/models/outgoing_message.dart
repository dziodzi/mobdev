import 'dart:convert';

/// Исход отправки сообщения (состояние элемента очереди).
enum OutgoingKind {
  /// Сообщение в очереди, отправка ещё не началась. Пока такой элемент не
  /// отправляется, его можно изменить или отменить.
  queued,

  /// Запрос выполняется («Отправляется»). Перед запросом статус сохраняется
  /// на диск, поэтому после перезапуска такой элемент становится
  /// [indeterminate].
  sending,

  /// Сервер подтвердил отправку и вернул id.
  sent,

  /// Ответа нет, но неизвестно, принял ли сервер сообщение.
  /// Автоматически повторять нельзя — только вручную, с предупреждением.
  indeterminate,

  /// Сервер явно отклонил запрос (4xx, 5xx). Повтор безопасен, но только
  /// вручную.
  failed,
}

/// Локальное исходящее сообщение (элемент очереди отправки).
class OutgoingMessage {
  const OutgoingMessage({
    required this.localId,
    required this.chat,
    required this.text,
    required this.kind,
    this.serverId,
    this.createdAt,
  });

  final String localId;
  final String chat;
  final String text;
  final OutgoingKind kind;
  final int? serverId;

  /// Время добавления в очередь (для сортировки и отображения).
  final DateTime? createdAt;

  bool get isQueued => kind == OutgoingKind.queued;
  bool get isSending => kind == OutgoingKind.sending;
  bool get isSent => kind == OutgoingKind.sent;
  bool get isIndeterminate => kind == OutgoingKind.indeterminate;
  bool get isFailed => kind == OutgoingKind.failed;

  /// Можно ли изменить/отменить элемент, пока его отправка не началась.
  bool get canEdit => kind == OutgoingKind.queued;

  /// Требует ли повтор ручного подтверждения с предупреждением о дубле.
  bool get retryNeedsWarning =>
      kind == OutgoingKind.indeterminate || kind == OutgoingKind.sending;

  OutgoingMessage copyWith({
    OutgoingKind? kind,
    int? serverId,
    String? text,
  }) => OutgoingMessage(
    localId: localId,
    chat: chat,
    text: text ?? this.text,
    kind: kind ?? this.kind,
    serverId: serverId ?? this.serverId,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => {
    'localId': localId,
    'chat': chat,
    'text': text,
    'kind': kind.name,
    if (serverId != null) 'serverId': serverId,
    if (createdAt != null) 'createdAt': createdAt!.millisecondsSinceEpoch,
  };

  static OutgoingMessage fromJson(Map<String, dynamic> json) {
    final kindName = json['kind']?.toString();
    final kind = OutgoingKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => OutgoingKind.indeterminate,
    );
    final serverId = json['serverId'];
    final created = json['createdAt'];
    return OutgoingMessage(
      localId: json['localId']?.toString() ?? '',
      chat: json['chat']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      // После перезапуска «отправляется» уже не выполняется: неизвестно,
      // дошёл ли запрос до сервера.
      kind: kind == OutgoingKind.sending ? OutgoingKind.indeterminate : kind,
      serverId: serverId is int
          ? serverId
          : int.tryParse(serverId?.toString() ?? ''),
      createdAt: created is int
          ? DateTime.fromMillisecondsSinceEpoch(created)
          : null,
    );
  }

  String toStorageString() => jsonEncode(toJson());

  static OutgoingMessage? fromStorageString(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return OutgoingMessage.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }
}
