// Ручная проверка DioChatApi на живом сервере (не входит в `flutter test`).
// Запуск: dart run tool/live_smoke.dart <username> <password>
import 'dart:io';

import 'package:lab3/data/api/chat_api.dart';
import 'package:lab3/data/api/dio_factory.dart';

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stdout.writeln('usage: dart run tool/live_smoke.dart <username> <password>');
    exit(2);
  }
  final api = DioChatApi(baseUrl: baseUrl, dio: createDio());
  try {
    await api.login(name: args[1], password: 'wrong-password');
    stdout.writeln('FAIL: wrong password accepted');
  } on ApiException catch (e) {
    stdout.writeln('wrong password -> kind=${e.kind} status=${e.statusCode}');
  }
  final token = await api.login(name: args[0], password: args[1]);
  stdout.writeln('login ok, token length=${token.length}');
  stdout.writeln('token valid: ${await api.isTokenValid(username: args[0], token: token)}');

  final channels = await api.channels();
  stdout.writeln('channels: ${channels.length}, first: ${channels.take(3).toList()}');

  final first = await api.channelMessages(channels.first, limit: 20);
  stdout.writeln(
    'page1: ${first.messages.map((m) => m.id).toList()} hasMore=${first.hasMore}',
  );
  if (first.messages.isNotEmpty) {
    // В приложении список сортируется по возрастанию id (mergeMessages).
    final oldest = first.messages
        .map((m) => m.id)
        .reduce((a, b) => a < b ? a : b);
    final older = await api.channelMessages(
      channels.first,
      beforeId: oldest,
      limit: 20,
    );
    stdout.writeln(
      'older: ${older.messages.map((m) => m.id).toList()} hasMore=${older.hasMore}',
    );
  }

  final id = await api.sendText(
    from: args[0],
    to: 'probe_oc_991',
    text: 'live smoke ${DateTime.now().toIso8601String()}',
  );
  stdout.writeln('sent id=$id');

  // Проверка, что неверный токен даёт unauthorized.
  try {
    await api.login(name: args[0], password: args[1]);
    stdout.writeln('re-login ok');
  } on ApiException catch (e) {
    stdout.writeln('re-login failed: ${e.kind}');
  }
  await api.logout();
  stdout.writeln('logout ok');
}
