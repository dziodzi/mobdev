import 'dart:convert';

import '../models/cached_chat.dart';
import 'cache_file_system.dart';

/// Локальный кэш переписки (каналы, сообщения), разделённый по аккаунтам.
///
/// * список каналов — `users/<account>/channels.json`;
/// * переписка канала — `users/<account>/chats/<hash>.json`;
/// * метаданные для лимита/удаления (размер, время последнего доступа) —
///   `users/<account>/meta.json`.
///
/// Лимит размера кэша сообщений: [maxMessageCacheBytes] (по умолчанию 20 МБ
/// на аккаунт). При превышении удаляются каналы, которые давно не открывали
/// (LRU), пока размер не станет ниже [targetMessageCacheBytes] (80% лимита).
/// Каналы без переписки (только в списке) весят мало и не удаляются.
abstract interface class MessageCacheStore {
  /// Все сохранённые переписки аккаунта `{chat: CachedChat}`.
  Future<Map<String, CachedChat>> loadChats(String account);

  /// Сохранить канал.
  Future<void> saveChat(String account, CachedChat chat);

  /// Удалить переписку канала (например, если сервер сообщил, что его нет).
  Future<void> removeChat(String account, String chat);

  /// Сохранённый список каналов.
  Future<List<String>?> loadChannels(String account);

  /// Сохранить список каналов.
  Future<void> saveChannels(String account, List<String> channels);

  /// Все сохранённые локальные данные аккаунта (при явном выходе).
  Future<void> clearAccount(String account);

  /// Текущий размер кэша сообщений аккаунта в байтах.
  Future<int> sizeOf(String account);
}

/// Кэш сообщений поверх файловой системы.
class FileMessageCacheStore implements MessageCacheStore {
  FileMessageCacheStore(
    this._fs, {
    this.maxMessageCacheBytes = defaultMaxMessageCacheBytes,
  });

  final CacheFileSystem _fs;
  final int maxMessageCacheBytes;

  /// Лимит по умолчанию — 20 МБ на аккаунт.
  static const int defaultMaxMessageCacheBytes = 20 * 1024 * 1024;

  /// После чистки оставляем не более 80% лимита, чтобы не чистить на
  /// каждом сохранении.
  static const double _targetRatio = 0.8;

  static String _accountDir(String account) =>
      'users/${_safeSegment(account)}';
  static String _channelsPath(String account) =>
      '${_accountDir(account)}/channels.json';
  static String _metaPath(String account) => '${_accountDir(account)}/meta.json';
  static String _chatsDir(String account) => '${_accountDir(account)}/chats';
  static String _chatPath(String account, String chat) =>
      '${_chatsDir(account)}/${_chatKey(chat)}.json';

  /// Имя файла канала: безопасная кодировка имени (не зависит от спецсимволов
  /// вроде `@`, `:` и `/`).
  static String _chatKey(String chat) {
    final bytes = utf8.encode(chat);
    final buffer = StringBuffer();
    for (final b in bytes) {
      final isAlphaNum =
          (b >= 48 && b <= 57) ||
          (b >= 65 && b <= 90) ||
          (b >= 97 && b <= 122) ||
          b == 95 ||
          b == 45;
      if (isAlphaNum) {
        buffer.writeCharCode(b);
      } else {
        buffer.write('%${b.toRadixString(16).padLeft(2, '0')}');
      }
    }
    return buffer.toString();
  }

  static String _safeSegment(String value) {
    final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9._@\-]'), '_');
    return cleaned.isEmpty ? '_' : cleaned;
  }

  /// Метаданные каналов: время последнего использования (для LRU) и
  /// сохранённый размер файла.
  Future<Map<String, _ChatMeta>> _loadMeta(String account) async {
    final raw = await _fs.readText(_metaPath(account));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, _ChatMeta>{};
      decoded.forEach((key, value) {
        if (value is Map) {
          result[key.toString()] = _ChatMeta(
            lastUsed: DateTime.fromMillisecondsSinceEpoch(
              int.tryParse(value['lastUsed']?.toString() ?? '') ?? 0,
            ),
            bytes: int.tryParse(value['bytes']?.toString() ?? '') ?? 0,
            seq: int.tryParse(value['seq']?.toString() ?? '') ?? 0,
          );
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveMeta(String account, Map<String, _ChatMeta> meta) async {
    final payload = <String, dynamic>{
      for (final e in meta.entries)
        e.key: {
          'lastUsed': e.value.lastUsed.millisecondsSinceEpoch,
          'bytes': e.value.bytes,
          'seq': e.value.seq,
        },
    };
    await _fs.writeText(_metaPath(account), jsonEncode(payload));
  }

  @override
  Future<Map<String, CachedChat>> loadChats(String account) async {
    final meta = await _loadMeta(account);
    final result = <String, CachedChat>{};
    for (final chat in meta.keys) {
      final raw = await _fs.readText(_chatPath(account, chat));
      if (raw == null || raw.isEmpty) continue;
      try {
        final parsed = CachedChat.fromJson(jsonDecode(raw));
        if (parsed != null) result[chat] = parsed;
      } catch (_) {
        // Повреждённый файл пропускаем.
      }
    }
    return result;
  }

  @override
  Future<void> saveChat(String account, CachedChat chat) async {
    final path = _chatPath(account, chat.chat);
    final content = jsonEncode(chat.toJson());
    await _fs.writeText(path, content);
    final meta = await _loadMeta(account);
    // Порядок последнего использования: монотонный счётчик (время в
    // миллисекундах может совпасть для нескольких сохранений подряд).
    var nextSeq = 0;
    for (final m in meta.values) {
      if (m.seq > nextSeq) nextSeq = m.seq;
    }
    meta[chat.chat] = _ChatMeta(
      lastUsed: DateTime.now(),
      bytes: utf8.encode(content).length,
      seq: nextSeq + 1,
    );
    await _saveMeta(account, meta);
    await _evictIfNeeded(account, meta);
  }

  @override
  Future<void> removeChat(String account, String chat) async {
    await _fs.delete(_chatPath(account, chat));
    final meta = await _loadMeta(account);
    if (meta.remove(chat) != null) {
      await _saveMeta(account, meta);
    }
  }

  @override
  Future<List<String>?> loadChannels(String account) async {
    final raw = await _fs.readText(_channelsPath(account));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded.map((e) => e.toString()).toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveChannels(String account, List<String> channels) async {
    await _fs.writeText(_channelsPath(account), jsonEncode(channels));
  }

  @override
  Future<void> clearAccount(String account) async {
    await _fs.deleteTree(_accountDir(account));
  }

  @override
  Future<int> sizeOf(String account) async {
    final meta = await _loadMeta(account);
    var total = 0;
    for (final m in meta.values) {
      total += m.bytes;
    }
    return total;
  }

  /// Удаляет самые давно не открытые каналы, пока размер не станет
  /// комфортным.
  Future<void> _evictIfNeeded(
    String account,
    Map<String, _ChatMeta> meta,
  ) async {
    var total = 0;
    for (final m in meta.values) {
      total += m.bytes;
    }
    if (total <= maxMessageCacheBytes) return;
    final target = (maxMessageCacheBytes * _targetRatio).floor();
    final byAge = meta.entries.toList()
      ..sort((a, b) {
        final bySeq = a.value.seq.compareTo(b.value.seq);
        if (bySeq != 0) return bySeq;
        return a.value.lastUsed.compareTo(b.value.lastUsed);
      });
    for (final entry in byAge) {
      if (total <= target) break;
      await _fs.delete(_chatPath(account, entry.key));
      total -= entry.value.bytes;
      meta.remove(entry.key);
    }
    await _saveMeta(account, meta);
  }
}

class _ChatMeta {
  const _ChatMeta({
    required this.lastUsed,
    required this.bytes,
    required this.seq,
  });

  final DateTime lastUsed;
  final int bytes;

  /// Монотонный номер последнего использования (для LRU).
  final int seq;
}
