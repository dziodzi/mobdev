import 'dart:convert';
import 'dart:typed_data';

import 'cache_file_system.dart';

/// Локальный кэш изображений: миниатюры и полноразмерные картинки,
/// разделённый по аккаунтам.
///
/// * миниатюры — `users/<account>/images/thumb/<ключ>.bin`;
/// * полные — `users/<account>/images/full/<ключ>.bin`;
/// * метаданные (размер и время последнего доступа) —
///   `users/<account>/images/meta.json`.
///
/// Лимит: 20 МБ на аккаунт. При превышении сначала удаляются самые давние
/// полноразмерные картинки (их можно скачать снова), а если этого не хватило
/// — самые давние миниатюры. Миниатюры в приоритете: без них офлайн-лента
/// теряет картинки.
abstract interface class ImageCacheStore {
  /// Байты миниатюры или `null`.
  Future<Uint8List?> readThumb(String account, String link);

  /// Байты полной картинки или `null`.
  Future<Uint8List?> readFull(String account, String link);

  /// Сохранить миниатюру.
  Future<void> saveThumb(String account, String link, Uint8List bytes);

  /// Сохранить полную картинку.
  Future<void> saveFull(String account, String link, Uint8List bytes);

  /// Удалить полную картинку (например, после ошибки декодирования).
  Future<void> deleteFull(String account, String link);

  /// Все сохранённые данные аккаунта (при явном выходе).
  Future<void> clearAccount(String account);

  /// Суммарный размер кэша изображений аккаунта в байтах.
  Future<int> sizeOf(String account);

  /// Список сохранённых ключей миниатюр (для диагностики/тестов).
  Future<List<String>> thumbKeys(String account);

  /// Список сохранённых ключей полных картинок.
  Future<List<String>> fullKeys(String account);
}

class FileImageCacheStore implements ImageCacheStore {
  FileImageCacheStore(
    this._fs, {
    this.maxImageCacheBytes = defaultMaxImageCacheBytes,
  });

  final CacheFileSystem _fs;
  final int maxImageCacheBytes;

  /// 20 МБ на аккаунт.
  static const int defaultMaxImageCacheBytes = 20 * 1024 * 1024;
  static const double _targetRatio = 0.8;

  static String _base(String account) => 'users/${_safeSegment(account)}/images';
  static String _meta(String account) => '${_base(account)}/meta.json';
  static String _thumb(String account, String link) =>
      '${_base(account)}/thumb/${_linkKey(link)}.bin';
  static String _full(String account, String link) =>
      '${_base(account)}/full/${_linkKey(link)}.bin';

  static String _safeSegment(String value) {
    final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9._@\-]'), '_');
    return cleaned.isEmpty ? '_' : cleaned;
  }

  static String _linkKey(String link) {
    final bytes = utf8.encode(link.trim());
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

  Future<Map<String, _ImageMeta>> _loadMeta(String account) async {
    final raw = await _fs.readText(_meta(account));
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, _ImageMeta>{};
      decoded.forEach((key, value) {
        if (value is Map) {
          result[key.toString()] = _ImageMeta(
            bytes: int.tryParse(value['bytes']?.toString() ?? '') ?? 0,
            lastUsed: DateTime.fromMillisecondsSinceEpoch(
              int.tryParse(value['lastUsed']?.toString() ?? '') ?? 0,
            ),
            full: value['full'] == true,
            seq: int.tryParse(value['seq']?.toString() ?? '') ?? 0,
          );
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveMeta(String account, Map<String, _ImageMeta> meta) async {
    await _fs.writeText(
      _meta(account),
      jsonEncode({
        for (final e in meta.entries)
          e.key: {
            'bytes': e.value.bytes,
            'lastUsed': e.value.lastUsed.millisecondsSinceEpoch,
            'full': e.value.full,
            'seq': e.value.seq,
          },
      }),
    );
  }

  String _metaKey(String link, {required bool full}) =>
      '${full ? 'f' : 't'}:${link.trim()}';

  @override
  Future<Uint8List?> readThumb(String account, String link) async {
    final bytes = await _fs.readBytes(_thumb(account, link));
    if (bytes != null) await _touch(account, link, full: false);
    return bytes;
  }

  @override
  Future<Uint8List?> readFull(String account, String link) async {
    final bytes = await _fs.readBytes(_full(account, link));
    if (bytes != null) await _touch(account, link, full: true);
    return bytes;
  }

  @override
  Future<void> saveThumb(String account, String link, Uint8List bytes) async {
    await _fs.writeBytes(_thumb(account, link), bytes);
    await _putMeta(account, link, bytes.length, full: false);
    await _evictIfNeeded(account);
  }

  @override
  Future<void> saveFull(String account, String link, Uint8List bytes) async {
    await _fs.writeBytes(_full(account, link), bytes);
    await _putMeta(account, link, bytes.length, full: true);
    await _evictIfNeeded(account);
  }

  @override
  Future<void> deleteFull(String account, String link) async {
    await _fs.delete(_full(account, link));
    final meta = await _loadMeta(account);
    if (meta.remove(_metaKey(link, full: true)) != null) {
      await _saveMeta(account, meta);
    }
  }

  @override
  Future<void> clearAccount(String account) async {
    await _fs.deleteTree(_base(account));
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

  @override
  Future<List<String>> thumbKeys(String account) async {
    final files = await _fs.listFiles('${_base(account)}/thumb');
    return [for (final f in files) f.path];
  }

  @override
  Future<List<String>> fullKeys(String account) async {
    final files = await _fs.listFiles('${_base(account)}/full');
    return [for (final f in files) f.path];
  }

  Future<void> _putMeta(
    String account,
    String link,
    int bytes, {
    required bool full,
  }) async {
    final meta = await _loadMeta(account);
    meta[_metaKey(link, full: full)] = _ImageMeta(
      bytes: bytes,
      lastUsed: DateTime.now(),
      full: full,
      seq: _nextSeq(meta),
    );
    await _saveMeta(account, meta);
  }

  Future<void> _touch(String account, String link, {required bool full}) async {
    final meta = await _loadMeta(account);
    final key = _metaKey(link, full: full);
    final current = meta[key];
    if (current == null) {
      // Файл без метаданных — восстанавливаем информацию из файла.
      final bytes = await _fs.readBytes(
        full ? _full(account, link) : _thumb(account, link),
      );
      if (bytes == null) return;
      meta[key] = _ImageMeta(
        bytes: bytes.length,
        lastUsed: DateTime.now(),
        full: full,
        seq: _nextSeq(meta),
      );
    } else {
      meta[key] = current.copyWith(lastUsed: DateTime.now(), seq: _nextSeq(meta));
    }
    await _saveMeta(account, meta);
  }

  /// Удаляет давно не использованные картинки: сначала полноразмерные,
  /// потом миниатюры, пока размер не станет ≤ 80% лимита.
  Future<void> _evictIfNeeded(String account) async {
    final meta = await _loadMeta(account);
    var total = 0;
    for (final m in meta.values) {
      total += m.bytes;
    }
    if (total <= maxImageCacheBytes) return;
    final target = (maxImageCacheBytes * _targetRatio).floor();
    final entries = meta.entries.toList()
      ..sort((a, b) {
        // Полные удаляем раньше (0), чем миниатюры (1), затем по давности.
        final byKind = (a.value.full ? 0 : 1).compareTo(b.value.full ? 0 : 1);
        if (byKind != 0) return byKind;
        final bySeq = a.value.seq.compareTo(b.value.seq);
        if (bySeq != 0) return bySeq;
        return a.value.lastUsed.compareTo(b.value.lastUsed);
      });
    for (final entry in entries) {
      if (total <= target) break;
      final value = entry.key;
      final sep = value.indexOf(':');
      if (sep < 0) continue;
      final link = value.substring(sep + 1);
      final full = value.startsWith('f:');
      await _fs.delete(full ? _full(account, link) : _thumb(account, link));
      total -= entry.value.bytes;
      meta.remove(entry.key);
    }
    await _saveMeta(account, meta);
  }
}

class _ImageMeta {
  const _ImageMeta({
    required this.bytes,
    required this.lastUsed,
    required this.full,
    required this.seq,
  });

  final int bytes;
  final DateTime lastUsed;
  final bool full;

  /// Монотонный номер последнего использования (для LRU).
  final int seq;

  _ImageMeta copyWith({DateTime? lastUsed, int? seq}) => _ImageMeta(
    bytes: bytes,
    lastUsed: lastUsed ?? this.lastUsed,
    full: full,
    seq: seq ?? this.seq,
  );
}

int _nextSeq(Map<String, _ImageMeta> meta) {
  var next = 0;
  for (final m in meta.values) {
    if (m.seq > next) next = m.seq;
  }
  return next + 1;
}

/// Кэш изображений в памяти (тесты).
class MemoryImageCacheStore implements ImageCacheStore {
  final Map<String, Map<String, Uint8List>> _thumbs = {};
  final Map<String, Map<String, Uint8List>> _fulls = {};

  @override
  Future<Uint8List?> readThumb(String account, String link) async =>
      _thumbs[account]?[link];

  @override
  Future<Uint8List?> readFull(String account, String link) async =>
      _fulls[account]?[link];

  @override
  Future<void> saveThumb(String account, String link, Uint8List bytes) async {
    (_thumbs[account] ??= {})[link] = bytes;
  }

  @override
  Future<void> saveFull(String account, String link, Uint8List bytes) async {
    (_fulls[account] ??= {})[link] = bytes;
  }

  @override
  Future<void> deleteFull(String account, String link) async {
    _fulls[account]?.remove(link);
  }

  @override
  Future<void> clearAccount(String account) async {
    _thumbs.remove(account);
    _fulls.remove(account);
  }

  @override
  Future<int> sizeOf(String account) async {
    var total = 0;
    for (final b in _thumbs[account]?.values ?? const <Uint8List>[]) {
      total += b.length;
    }
    for (final b in _fulls[account]?.values ?? const <Uint8List>[]) {
      total += b.length;
    }
    return total;
  }

  @override
  Future<List<String>> thumbKeys(String account) async =>
      _thumbs[account]?.keys.toList() ?? const [];

  @override
  Future<List<String>> fullKeys(String account) async =>
      _fulls[account]?.keys.toList() ?? const [];
}
