import 'package:dio/dio.dart';

import '../models/chat_message.dart';

export '../models/api_error.dart';

/// HTTP-клиент сервера чатов.
///
/// Ничего не логирует, чтобы пароль и токен не попали в логи.
abstract interface class ChatApi {
  /// Логин: возвращает токен сессии.
  Future<String> login({required String name, required String password});

  /// Список каналов.
  Future<List<String>> channels();

  /// История сообщений канала (не более 20 за запрос).
  ///
  /// Без [beforeId] — самые новые сообщения; с [beforeId] — сообщения с id
  /// меньше него. [HistoryPage.messages] отсортированы по возрастанию id,
  /// [HistoryPage.hasMore] — есть ли ещё более старые сообщения.
  Future<HistoryPage> channelMessages(
    String channel, {
    int? beforeId,
    int limit = 20,
  });

  /// Отправка текстового сообщения. Возвращает серверный id.
  ///
  /// Бросает [ApiException]:
  /// * [ApiErrorKind.network] — соединение не установлено;
  /// * [ApiErrorKind.indeterminate] — запрос мог дойти до сервера, но ответ
  ///   потерян. Повторять автоматически нельзя;
  /// * [ApiErrorKind.request] — сервер явно отклонил запрос (4xx);
  /// * [ApiErrorKind.server] — сервер ответил 5xx;
  /// * [ApiErrorKind.unauthorized] — 401.
  Future<int> sendText({
    required String from,
    required String to,
    required String text,
  });

  /// Проверка токена (используется при восстановлении сессии).
  Future<bool> isTokenValid({required String username, required String token});

  /// Лучшая попытка завершить сессию на сервере.
  Future<void> logout();

  /// Адрес миниатюры изображения (для `Image.network`).
  String thumbUrl(String link);

  /// Адрес полного изображения.
  String imgUrl(String link);
}

/// Реализация поверх Dio.
class DioChatApi implements ChatApi {
  DioChatApi({
    required String baseUrl,
    required Dio dio,
    this.requestTimeout = const Duration(seconds: 15),
  }) : _base = baseUrl.endsWith('/')
           ? baseUrl.substring(0, baseUrl.length - 1)
           : baseUrl,
       // ignore: prefer_initializing_formals
       _dio = dio;

  final String _base;
  final Dio _dio;
  final Duration requestTimeout;

  /// Максимальный id для запроса последней страницы (Int32 max — сервер
  /// хранит id в разумных пределах, а большее значение принимает тоже).
  static const int _maxMessageId = 2147483647;

  String? _token;

  /// Токен текущей сессии (нужен для WebSocket).
  String? get token => _token;

  void setToken(String? token) => _token = token;

  Map<String, String> _authHeaders() =>
      _token == null ? const {} : {'X-Auth-Token': _token!};

  Options _jsonOptions({bool auth = false}) => Options(
    contentType: Headers.jsonContentType,
    responseType: ResponseType.plain,
    headers: auth ? _authHeaders() : null,
    receiveTimeout: requestTimeout,
    sendTimeout: requestTimeout,
  );

  @override
  Future<String> login({
    required String name,
    required String password,
  }) async {
    final response = await _guard(
      () => _dio.post<String>(
        '$_base/login',
        data: {'name': name, 'pwd': password},
        options: _jsonOptions(),
      ),
    );
    final token = _stripQuotes((response.data ?? '').trim());
    if (token.isEmpty) {
      throw const ApiException(ApiErrorKind.server, message: 'empty token');
    }
    _token = token;
    return token;
  }

  @override
  Future<List<String>> channels() async {
    final response = await _guard(
      () => _dio.get<dynamic>(
        '$_base/channels',
        options: Options(receiveTimeout: requestTimeout),
      ),
    );
    final data = response.data;
    if (data is! List) {
      throw const ApiException(ApiErrorKind.server, message: 'channels');
    }
    return data.map((e) => e.toString()).toList(growable: false);
  }

  @override
  Future<HistoryPage> channelMessages(
    String channel, {
    int? beforeId,
    int limit = 20,
  }) async {
    final cappedLimit = limit > 20 ? 20 : (limit < 1 ? 1 : limit);
    // Сервер отдаёт `reverse=true` сообщения с id МЕНЬШЕ lastKnownId (новые
    // сверху). Без lastKnownId он вернул бы начало истории, поэтому для
    // «последней страницы» передаём максимальный id.
    final response = await _guard(
      () => _dio.get<dynamic>(
        '$_base/channel/${Uri.encodeComponent(channel)}',
        queryParameters: {
          'limit': cappedLimit,
          'lastKnownId': beforeId ?? _maxMessageId,
          'reverse': true,
        },
        options: Options(receiveTimeout: requestTimeout),
      ),
    );
    final data = response.data;
    if (data is! List) {
      throw const ApiException(ApiErrorKind.server, message: 'messages');
    }
    final messages = data
        .whereType<Map>()
        .map((m) => ChatMessage.fromJson(Map<String, dynamic>.from(m)))
        .toList(growable: false);
    return HistoryPage(
      messages: messages,
      hasMore: messages.length >= cappedLimit,
    );
  }

  @override
  Future<int> sendText({
    required String from,
    required String to,
    required String text,
  }) async {
    final response = await _guard(
      () => _dio.post<String>(
        '$_base/messages',
        data: {
          'from': from,
          'to': to,
          'data': {
            'Text': {'text': text},
          },
        },
        options: _jsonOptions(auth: true),
      ),
      idempotent: false,
    );
    final raw = (response.data ?? '').trim();
    final id = int.tryParse(raw) ?? int.tryParse(_stripQuotes(raw));
    if (id == null) {
      throw const ApiException(ApiErrorKind.server, message: 'message id');
    }
    return id;
  }

  @override
  Future<bool> isTokenValid({
    required String username,
    required String token,
  }) async {
    try {
      await _guard(
        () => _dio.get<dynamic>(
          '$_base/inbox/${Uri.encodeComponent(username)}',
          queryParameters: {'limit': 1},
          options: Options(
            headers: {'X-Auth-Token': token},
            receiveTimeout: requestTimeout,
          ),
        ),
      );
      return true;
    } on ApiException catch (e) {
      if (e.kind == ApiErrorKind.unauthorized) return false;
      rethrow;
    }
  }

  @override
  Future<void> logout() async {
    try {
      await _dio
          .post<dynamic>(
            '$_base/logout',
            options: Options(
              headers: _authHeaders(),
              receiveTimeout: const Duration(seconds: 5),
              sendTimeout: const Duration(seconds: 5),
            ),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {
      // На сервере может не быть этого эндпоинта — выход происходит локально.
    }
    _token = null;
  }

  @override
  String thumbUrl(String link) => '$_base/thumb/${cleanLink(link)}';

  @override
  String imgUrl(String link) => '$_base/img/${cleanLink(link)}';

  static String cleanLink(String link) {
    final trimmed = link.trim();
    return trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
  }

  static String stripQuotes(String s) => _stripQuotes(s);

  static String _stripQuotes(String s) {
    if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
      return s.substring(1, s.length - 1);
    }
    return s;
  }

  /// Преобразует ошибки Dio в [ApiException].
  ///
  /// [idempotent] = false: если ответ не получен (таймаут, обрыв после
  /// возможной отправки), неизвестно, принял ли сервер запрос.
  Future<Response<T>> _guard<T>(
    Future<Response<T>> Function() request, {
    bool idempotent = true,
  }) async {
    try {
      return await request();
    } on ApiException {
      rethrow;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        if (status == 401) {
          throw ApiException(ApiErrorKind.unauthorized, statusCode: status);
        }
        if (status == 400 || status == 403 || status == 404 || status == 422) {
          throw ApiException(ApiErrorKind.request, statusCode: status);
        }
        throw ApiException(ApiErrorKind.server, statusCode: status);
      }
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.connectionError:
        case DioExceptionType.badCertificate:
          // Не удалось даже соединиться: запрос точно не ушёл, его можно
          // спокойно повторить (в т.ч. поставить в очередь ожидания связи).
          throw ApiException(ApiErrorKind.network, message: e.type.name);
        case DioExceptionType.cancel:
          throw const ApiException(ApiErrorKind.network, message: 'cancelled');
        default:
          // sendTimeout, receiveTimeout, unknown — ответа нет, но запрос мог
          // дойти до сервера.
          throw ApiException(
            idempotent ? ApiErrorKind.network : ApiErrorKind.indeterminate,
            message: e.type.name,
          );
      }
    } on FormatException catch (e) {
      throw ApiException(ApiErrorKind.server, message: e.message);
    } on TypeError catch (e) {
      throw ApiException(ApiErrorKind.server, message: e.toString());
    }
  }
}
