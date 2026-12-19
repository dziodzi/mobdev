import 'package:dio/dio.dart';

import 'chat_api.dart';

/// Базовый адрес сервера (можно переопределить при сборке:
/// `--dart-define=LAB4_SERVER=https://host`).
const String baseUrl = String.fromEnvironment(
  'LAB4_SERVER',
  defaultValue: 'https://faerytea.name',
);

/// Базовый адрес WebSocket.
const String wsBaseUrl = String.fromEnvironment(
  'LAB4_WS',
  defaultValue: 'wss://faerytea.name',
);

/// Фабрика HTTP-клиента.
///
/// Никаких перехватчиков с логированием тел: пароль и токен не должны
/// попадать в логи.
Dio createDio() {
  return Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      headers: const {'Accept': 'application/json'},
      validateStatus: (status) =>
          status != null && status >= 200 && status < 300,
    ),
  );
}

/// Создаёт API-клиент. Готовый [dio] можно передать, чтобы он же
/// использовался для загрузки картинок в кэш.
ChatApi createChatApi({Dio? dio}) =>
    DioChatApi(baseUrl: baseUrl, dio: dio ?? createDio());
