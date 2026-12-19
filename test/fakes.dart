import 'dart:convert';
import 'dart:typed_data';

import 'package:channels/alerts.dart';
import 'package:channels/cache.dart';
import 'package:channels/vault.dart';

class Memory extends Vault {
  Memory() : super('test');
  Json? value;
  @override
  Future<void> write(Json? data) async {
    value = data;
  }

  @override
  Future<Json?> read() async => value;
}

class Store implements Cache {
  final records = <String, Map<String, Json>>{};
  @override
  Future<Map<String, Json>> read(String account) async =>
      records[account] ?? {};
  @override
  Future<void> put(String account, String key, Json value) async {
    (records[account] ??= {})[key] = jsonDecode(jsonEncode(value));
  }

  @override
  Future<void> clear(String account) async {
    records.remove(account);
  }

  @override
  Future<Uint8List?> image(String account, String key) async => null;
  @override
  Future<void> storeImage(String account, String key, Uint8List bytes) async {}
}

class Inbox extends Alerts {
  bool granted = true;
  final events = <String>[];
  @override
  Future<bool> permission() async => granted;
  @override
  Future<bool> show(String account, String room, String body) async {
    events.add('$account/$room/$body');
    return true;
  }

  @override
  Future<void> clear(String account) async {
    events.removeWhere((e) => e.startsWith('$account/'));
  }
}
