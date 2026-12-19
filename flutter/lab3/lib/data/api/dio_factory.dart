import 'package:dio/dio.dart';

import 'chat_api.dart';

/// Базовый адрес сервера (можно переопределить при сборке:
/// `--dart-define=LAB3_SERVER=https://host`).
const String baseUrl = String.fromEnvironment(
  'LAB3_SERVER',
  defaultValue: 'https://faerytea.name',
);

/// Базовый адрес WebSocket.
const String wsBaseUrl = String.fromEnvironment(
  'LAB3_WS',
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

/// Создаёт API-клиент.
ChatApi createChatApi() => DioChatApi(baseUrl: baseUrl, dio: createDio());
