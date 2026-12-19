/// Категория ошибки, от которой зависит текст для пользователя.
enum ApiErrorKind {
  /// Нет соединения, таймаут, обрыв — «Не удалось связаться с сервером».
  network,

  /// Сервер ответил 5xx / невалидным телом — «Сервис временно недоступен».
  server,

  /// 401 — сессия завершена.
  unauthorized,

  /// Прочие 4xx (400, 403, 404, ...).
  request,

  /// Ответ не успели получить: неизвестно, принял ли сервер запрос.
  indeterminate,
}

/// Ошибка обращения к API. В [message] не попадают пароли и токены.
class ApiException implements Exception {
  const ApiException(this.kind, {this.statusCode, this.message});

  final ApiErrorKind kind;
  final int? statusCode;

  /// Техническое описание для диагностики (без секретов).
  final String? message;

  @override
  String toString() => 'ApiException($kind, $statusCode, $message)';
}
