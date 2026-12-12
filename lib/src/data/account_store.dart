import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/chat_message.dart';

class CachedThread {
  const CachedThread({required this.messages, required this.hasOlder});

  final List<ChatMessage> messages;
  final bool hasOlder;
}

class QueuedOutgoing {
  const QueuedOutgoing({
    required this.id,
    required this.channel,
    required this.text,
    required this.status,
  });

  final String id;
  final String channel;
  final String text;
  final OutgoingStatus status;

  QueuedOutgoing copyWith({OutgoingStatus? status, String? text}) {
    return QueuedOutgoing(
      id: id,
      channel: channel,
      text: text ?? this.text,
      status: status ?? this.status,
    );
  }

  factory QueuedOutgoing.fromJson(Map<String, dynamic> json) {
    final raw = '${json['status']}';
    final status = OutgoingStatus.values.firstWhere(
      (item) => item.name == raw,
      orElse: () => OutgoingStatus.queued,
    );
    return QueuedOutgoing(
      id: '${json['id']}',
      channel: '${json['channel']}',
      text: '${json['text'] ?? ''}',
      status: status == OutgoingStatus.sending
          ? OutgoingStatus.unconfirmed
          : status,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'channel': channel,
    'text': text,
    'status': status.name,
  };
}

String accountUserPrefix(String user) =>
    'account:${Uri.encodeComponent(user)}:';

abstract class AccountStore {
  Future<List<String>?> readChannels(String user);

  Future<void> writeChannels(String user, List<String> channels);

  Future<CachedThread?> readThread(String user, String channel);

  Future<void> writeThread(String user, String channel, CachedThread thread);

  Future<String?> readLastReadId(String user, String channel);

  Future<void> writeLastReadId(String user, String channel, String id);

  Future<Set<String>> readMuted(String user);

  Future<void> writeMuted(String user, Set<String> muted);

  Future<String?> readNotifiedId(String user, String channel);

  Future<void> writeNotifiedId(String user, String channel, String id);

  Future<List<QueuedOutgoing>> readQueue(String user);

  Future<void> writeQueue(String user, List<QueuedOutgoing> queue);

  Future<void> clearUser(String user);
}

class PreferencesAccountStore implements AccountStore {
  PreferencesAccountStore(this._prefs);

  final SharedPreferences _prefs;
  Future<void> _queue = Future<void>.value();

  @override
  Future<List<String>?> readChannels(String user) async {
    final raw = _prefs.getString('${accountUserPrefix(user)}channels');
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    return [for (final item in decoded) '$item'];
  }

  @override
  Future<void> writeChannels(String user, List<String> channels) {
    return _enqueue(
      () => _prefs.setString(
        '${accountUserPrefix(user)}channels',
        jsonEncode(channels),
      ),
    );
  }

  @override
  Future<CachedThread?> readThread(String user, String channel) async {
    final raw = _prefs.getString(_threadKey(user, channel));
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final messages = decoded['messages'];
    if (messages is! List) return null;
    return CachedThread(
      messages: [
        for (final item in messages)
          if (item is Map)
            ChatMessage.fromJson(Map<String, dynamic>.from(item)),
      ],
      hasOlder: decoded['hasOlder'] == true,
    );
  }

  @override
  Future<void> writeThread(String user, String channel, CachedThread thread) {
    final trimmed = _trimMessages(thread.messages);
    return _enqueue(
      () => _prefs.setString(
        _threadKey(user, channel),
        jsonEncode({
          'messages': [for (final message in trimmed) message.toJson()],
          'hasOlder': thread.hasOlder || trimmed.length < thread.messages.length,
        }),
      ),
    );
  }

  @override
  Future<String?> readLastReadId(String user, String channel) async =>
      _prefs.getString('${accountUserPrefix(user)}read:${Uri.encodeComponent(channel)}');

  @override
  Future<void> writeLastReadId(String user, String channel, String id) {
    return _enqueue(
      () => _prefs.setString(
        '${accountUserPrefix(user)}read:${Uri.encodeComponent(channel)}',
        id,
      ),
    );
  }

  @override
  Future<Set<String>> readMuted(String user) async {
    final raw = _prefs.getStringList('${accountUserPrefix(user)}muted');
    return {...?raw};
  }

  @override
  Future<void> writeMuted(String user, Set<String> muted) {
    return _enqueue(
      () => _prefs.setStringList(
        '${accountUserPrefix(user)}muted',
        muted.toList(),
      ),
    );
  }

  @override
  Future<String?> readNotifiedId(String user, String channel) async =>
      _prefs.getString(
        '${accountUserPrefix(user)}notified:${Uri.encodeComponent(channel)}',
      );

  @override
  Future<void> writeNotifiedId(String user, String channel, String id) {
    return _enqueue(
      () => _prefs.setString(
        '${accountUserPrefix(user)}notified:${Uri.encodeComponent(channel)}',
        id,
      ),
    );
  }

  @override
  Future<List<QueuedOutgoing>> readQueue(String user) async {
    final raw = _prefs.getString('${accountUserPrefix(user)}queue');
    if (raw == null) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is Map)
          QueuedOutgoing.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  @override
  Future<void> writeQueue(String user, List<QueuedOutgoing> queue) {
    return _enqueue(
      () => _prefs.setString(
        '${accountUserPrefix(user)}queue',
        jsonEncode([for (final item in queue) item.toJson()]),
      ),
    );
  }

  @override
  Future<void> clearUser(String user) {
    final prefix = accountUserPrefix(user);
    return _enqueue(() async {
      final keys = _prefs.getKeys().where((key) => key.startsWith(prefix)).toList();
      for (final key in keys) {
        await _prefs.remove(key);
      }
    });
  }

  String _threadKey(String user, String channel) =>
      '${accountUserPrefix(user)}msg:${Uri.encodeComponent(channel)}';

  List<ChatMessage> _trimMessages(List<ChatMessage> messages) {
    if (messages.length <= 200) return messages;
    return messages.sublist(messages.length - 200);
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final done = _queue.then((_) => action());
    _queue = done.catchError((Object _) {});
    return done;
  }
}
