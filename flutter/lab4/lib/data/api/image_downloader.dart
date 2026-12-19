import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'chat_api.dart';

/// Загрузка байтов изображений по URL (миниатюра/полная картинка).
///
/// Используется, чтобы складывать полученные картинки в локальный кэш и
/// показывать их офлайн. В тестах подменяется фейком.
abstract interface class ImageDownloader {
  /// Скачать байты. Бросает [ApiException]:
  /// * [ApiErrorKind.network] — нет связи/таймаут;
  /// * [ApiErrorKind.server] — 5xx/невалидный ответ;
  /// * [ApiErrorKind.request] — 4xx (например, 404).
  Future<Uint8List> download(String url);
}

/// Реализация поверх Dio (без логирования URL с токенами — их здесь нет).
class DioImageDownloader implements ImageDownloader {
  DioImageDownloader(this._dio);

  final Dio _dio;

  @override
  Future<Uint8List> download(String url) async {
    try {
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 20),
        ),
      );
      final data = response.data;
      if (data == null) {
        throw const ApiException(ApiErrorKind.server, message: 'empty image');
      }
      return Uint8List.fromList(data);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status != null) {
        if (status >= 400 && status < 500) {
          throw ApiException(ApiErrorKind.request, statusCode: status);
        }
        throw ApiException(ApiErrorKind.server, statusCode: status);
      }
      throw ApiException(ApiErrorKind.network, message: e.type.name);
    }
  }
}
