import 'dart:convert';

/// Исход отправки сообщения.
enum OutgoingKind {
  /// Запрос ещё выполняется.
  sending,

  /// Сервер подтвердил отправку и вернул id.
  sent,

  /// Ответа нет, но неизвестно, принял ли сервер сообщение.
  /// Автоматически повторять нельзя — только вручную, с предупреждением.
  failed,
}

/// Локальное исходящее сообщение (или его черновик после неудачи).
class OutgoingMessage {
  const OutgoingMessage({
    required this.localId,
    required this.chat,
    required this.text,
    required this.kind,
    this.serverId,
  });

  final String localId;
  final String chat;
  final String text;
  final OutgoingKind kind;
  final int? serverId;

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
  );

  Map<String, dynamic> toJson() => {
    'localId': localId,
    'chat': chat,
    'text': text,
    'kind': kind.name,
    if (serverId != null) 'serverId': serverId,
  };

  static OutgoingMessage fromJson(Map<String, dynamic> json) {
    final kindName = json['kind']?.toString();
    final kind = OutgoingKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => OutgoingKind.failed,
    );
    final serverId = json['serverId'];
    return OutgoingMessage(
      localId: json['localId']?.toString() ?? '',
      chat: json['chat']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      // После перезапуска «отправляется» уже не выполняется — считаем, что
      // результат неизвестен.
      kind: kind == OutgoingKind.sending ? OutgoingKind.failed : kind,
      serverId: serverId is int
          ? serverId
          : int.tryParse(serverId?.toString() ?? ''),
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
