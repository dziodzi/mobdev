import 'package:flutter_local_notifications/flutter_local_notifications.dart';

typedef NotificationTap = void Function(String channel);

abstract class LocalNotifier {
  Future<void> init({NotificationTap? onTap});

  Future<bool> requestPermission();

  Future<void> showChannelUpdate({
    required String channel,
    required int count,
    required String body,
  });

  Future<void> cancelAll();

  Future<String?> launchChannel();
}

class FlutterLocalNotifier implements LocalNotifier {
  FlutterLocalNotifier([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  NotificationTap? _onTap;
  bool _ready = false;

  @override
  Future<void> init({NotificationTap? onTap}) async {
    _onTap = onTap;
    if (_ready) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _onTap?.call(payload);
      },
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return true;
    return await android.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> showChannelUpdate({
    required String channel,
    required int count,
    required String body,
  }) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'channel_updates',
        'Новые сообщения',
        channelDescription: 'Уведомления о новых сообщениях в каналах',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
    );
    await _plugin.show(
      id: channel.hashCode & 0x7fffffff,
      title: channel,
      body: body,
      notificationDetails: details,
      payload: channel,
    );
  }

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<String?> launchChannel() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp != true) return null;
    final payload = details!.notificationResponse?.payload;
    if (payload == null || payload.isEmpty) return null;
    return payload;
  }
}
