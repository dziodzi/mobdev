import 'dart:io';

import 'package:channels/api.dart';
import 'package:http/http.dart';

/// Public endpoints only. No account or test posts are created.
Future<void> main() async {
  final client = Client();
  final api = Api(client);
  try {
    const channel = '1@channel';
    final names = await api.channels('');
    if (!names.contains(channel)) throw StateError('Missing public channel');
    var cursor = 2147483647;
    final seen = <int>{};
    String? link;
    for (int i = 0; i < 3; i++) {
      final messages = await api.page('', channel, cursor);
      if (messages.isEmpty || messages.length > 20) {
        throw StateError('Page size');
      }
      for (final msg in messages) {
        if (msg.id >= cursor || !seen.add(msg.id)) {
          throw StateError('Invalid page');
        }
        link ??= msg.link;
      }
      cursor = seen.reduce((a, b) => a < b ? a : b);
    }
    if (link != null) {
      for (final full in [false, true]) {
        final bytes = await api.picture('', link, full);
        if (bytes.isEmpty) throw StateError('Missing image');
      }
    }
    stdout.writeln(
      'Channels: ${names.length}, messages: ${seen.length}, image checked: ${link != null}',
    );
  } finally {
    client.close();
  }
}
