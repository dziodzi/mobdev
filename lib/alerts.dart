import 'package:flutter/services.dart';

class Alerts {
  const Alerts();
  static const _channel = MethodChannel('channels/alerts');

  Future<void> listen(void Function(String account, String room) open) async {
    void route(dynamic data) {
      if (data is Map && data['account'] is String && data['room'] is String) {
        open(data['account'], data['room']);
      }
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') route(call.arguments);
    });
    route(await _channel.invokeMethod('ready'));
  }

  Future<bool> permission() async =>
      await _channel.invokeMethod<bool>('permission') ?? false;
  Future<bool> show(String account, String room, String body) async =>
      await _channel.invokeMethod<bool>('show', {
        'account': account,
        'room': room,
        'body': body,
      }) ??
      false;
  Future<void> clear(String account) =>
      _channel.invokeMethod('clear', {'account': account});
}
