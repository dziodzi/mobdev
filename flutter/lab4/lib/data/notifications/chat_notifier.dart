import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Человекочитаемое имя/описание системного канала уведомлений Android.
const String notificationsChannelName = 'Сообщения в каналах';
const String notificationsChannelDescription =
    'Уведомления о новых сообщениях в других каналах';

/// Абстракция локальных уведомлений (для подмены в тестах).
///
/// Реализация по умолчанию — [LocalChatNotifier] поверх
/// `flutter_local_notifications`. Уведомления — только локальные, по
/// результатам проверок в активном приложении.
abstract interface class ChatNotifier {
  /// Инициализация плагина (каналы, обработчик нажатий). Вызывается один
  /// раз при запуске.
  Future<void> init();

  /// Есть ли разрешение на уведомления. На Android 13+ запрашивает
  /// разрешение у пользователя (если ещё не спрашивали). Возвращает `true`,
  /// если уведомления разрешены. При отказе остальные функции продолжают
  /// работать.
  Future<bool> ensurePermission();

  /// Настройка уведомлений канала в системе.
  Future<void> configureChannel({
    required String id,
    required String name,
    required String description,
  });

  /// Показать уведомление о новых сообщениях в канале.
  Future<void> show({
    required int id,
    required String channelId,
    required String title,
    required String body,
    required String payload,
  });

  /// Убрать уведомление канала (например, когда оно прочитано).
  Future<void> cancel(int id);

  /// Убрать все уведомления (при явном выходе).
  Future<void> cancelAll();

  /// Нажатия на уведомления, пока приложение работает.
  Stream<String> get taps;

  /// Payload уведомления, из которого запущено приложение (если оно было
  /// закрыто и нажатие на уже доставленное уведомление открыло его).
  /// Возвращает `null`, если запуск не из уведомления.
  Future<String?> consumeLaunchPayload();
}

/// Реализация поверх flutter_local_notifications.
class LocalChatNotifier implements ChatNotifier {
  LocalChatNotifier([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final _taps = StreamController<String>.broadcast();
  bool _initialized = false;
  bool _permissionAsked = false;

  /// Иконка по умолчанию для Android (`@drawable/ic_notification`).
  ///
  /// Это именно drawable, а не `mipmap/ic_launcher`: плагин ищет иконку
  /// среди drawable-ресурсов, иначе `initialize` падает с `invalid_icon` и
  /// уведомления вообще не показываются.
  static const String _defaultIcon = 'ic_notification';

  @override
  Future<void> init() async {
    if (_initialized) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(_defaultIcon),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) {
            _taps.add(payload);
          }
        },
      );
      _initialized = true;
    } catch (e) {
      // На платформах без плагина (desktop/tests) просто не показываем
      // уведомления — остальное приложение работает.
      debugPrint('notifications init failed: $e');
    }
  }

  @override
  Future<bool> ensurePermission() async {
    await init();
    if (!_initialized) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (android == null) return false;
        if (!_permissionAsked) {
          _permissionAsked = true;
          final granted = await android.requestNotificationsPermission();
          // На Android < 13 метода нет/возвращается null — считаем, что
          // уведомления разрешены.
          if (granted == null) {
            return await android.areNotificationsEnabled() ?? true;
          }
          return granted;
        }
        return await android.areNotificationsEnabled() ?? false;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >();
        if (ios == null) return false;
        if (!_permissionAsked) {
          _permissionAsked = true;
          return await ios.requestPermissions(
                alert: true,
                badge: true,
                sound: true,
              ) ??
              false;
        }
        return true;
      }
      return true;
    } catch (e) {
      debugPrint('notifications permission failed: $e');
      return false;
    }
  }

  @override
  Future<void> configureChannel({
    required String id,
    required String name,
    required String description,
  }) async {
    await init();
    if (!_initialized) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await android?.createNotificationChannel(
          AndroidNotificationChannel(
            id,
            name,
            description: description,
            importance: Importance.high,
          ),
        );
      }
    } catch (e) {
      debugPrint('notifications channel failed: $e');
    }
  }

  @override
  Future<void> show({
    required int id,
    required String channelId,
    required String title,
    required String body,
    required String payload,
  }) async {
    await init();
    if (!_initialized) return;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelId,
            importance: Importance.high,
            priority: Priority.high,
            // Одно уведомление на канал: новое заменяет старое.
            onlyAlertOnce: false,
          ),
          iOS: const DarwinNotificationDetails(),
        ),
      );
    } catch (e) {
      debugPrint('notifications show failed: $e');
    }
  }

  @override
  Future<void> cancel(int id) async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  @override
  Future<void> cancelAll() async {
    if (!_initialized) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  @override
  Stream<String> get taps => _taps.stream;

  @override
  Future<String?> consumeLaunchPayload() async {
    await init();
    if (!_initialized) return null;
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details == null || !details.didNotificationLaunchApp) return null;
      final payload = details.notificationResponse?.payload;
      return (payload == null || payload.isEmpty) ? null : payload;
    } catch (_) {
      return null;
    }
  }

  /// Освобождение ресурсов (для тестов).
  Future<void> dispose() async {
    await _taps.close();
  }
}
