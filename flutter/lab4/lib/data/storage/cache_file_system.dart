import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Минимальная абстракция файловой системы для локального кэша и картинок.
///
/// Позволяет тестировать хранилища без реального диска: в тестах
/// используется [MemoryFileSystem], в приложении — [IoFileSystem] с папкой
/// из `path_provider`.
abstract interface class CacheFileSystem {
  /// Прочитать файл как строку или `null`, если его нет.
  Future<String?> readText(String path);

  /// Записать строку (UTF-8) в файл, создав каталоги.
  Future<void> writeText(String path, String content);

  /// Прочитать файл как байты или `null`, если его нет.
  Future<Uint8List?> readBytes(String path);

  /// Записать байты в файл, создав каталоги.
  Future<void> writeBytes(String path, Uint8List bytes);

  /// Есть ли файл.
  Future<bool> exists(String path);

  /// Удалить файл (если его нет — ничего не делает).
  Future<void> delete(String path);

  /// Удалить всё содержимое каталога [prefix] (рекурсивно).
  Future<void> deleteTree(String prefix);

  /// Все файлы в каталоге [prefix] рекурсивно: пути и размеры в байтах.
  Future<List<CacheFileInfo>> listFiles(String prefix);

  /// Полный размер каталога [prefix] в байтах.
  Future<int> treeSize(String prefix);
}

/// Описание файла для подсчёта размера кэша и удаления старых данных.
class CacheFileInfo {
  const CacheFileInfo({
    required this.path,
    required this.size,
    required this.modified,
  });

  final String path;
  final int size;
  final DateTime modified;
}

/// Файловая система на реальном диске (Android/iOS/desktop).
class IoFileSystem implements CacheFileSystem {
  IoFileSystem(this.root);

  /// Корневой каталог приложения (например, application support dir).
  final String root;

  String _abs(String path) {
    final normalized = path.replaceAll('\\', '/');
    return normalized.startsWith('/')
        ? '$root${normalized.replaceAll('/', Platform.pathSeparator)}'
        : '$root${Platform.pathSeparator}'
              '${normalized.replaceAll('/', Platform.pathSeparator)}';
  }

  @override
  Future<String?> readText(String path) async {
    final file = File(_abs(path));
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> writeText(String path, String content) async {
    final file = File(_abs(path));
    await _ensureParent(file);
    await file.writeAsString(content, flush: true);
  }

  @override
  Future<Uint8List?> readBytes(String path) async {
    final file = File(_abs(path));
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    final file = File(_abs(path));
    await _ensureParent(file);
    await file.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<bool> exists(String path) => File(_abs(path)).exists();

  @override
  Future<void> delete(String path) async {
    final file = File(_abs(path));
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<void> deleteTree(String prefix) async {
    final dir = Directory(_abs(prefix));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    // На случай, если [prefix] — это файл, а не каталог.
    final file = File(_abs(prefix));
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<List<CacheFileInfo>> listFiles(String prefix) async {
    final dir = Directory(_abs(prefix));
    if (!await dir.exists()) return const [];
    final result = <CacheFileInfo>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final stat = await entity.stat();
        result.add(
          CacheFileInfo(
            path: _relative(entity.path),
            size: stat.size,
            modified: stat.modified,
          ),
        );
      }
    }
    return result;
  }

  @override
  Future<int> treeSize(String prefix) async {
    final files = await listFiles(prefix);
    var total = 0;
    for (final f in files) {
      total += f.size;
    }
    return total;
  }

  String _relative(String absolute) {
    final rootNorm = root.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final absNorm = absolute.replaceAll('\\', '/');
    if (absNorm.startsWith('$rootNorm/')) {
      return absNorm.substring(rootNorm.length + 1);
    }
    return absNorm;
  }

  Future<void> _ensureParent(File file) async {
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
  }
}

/// Хранилище в памяти (для тестов и превью).
class MemoryFileSystem implements CacheFileSystem {
  final Map<String, Uint8List> _files = {};
  final Map<String, DateTime> _modified = {};

  @override
  Future<String?> readText(String path) async {
    final bytes = _files[path];
    if (bytes == null) return null;
    return utf8.decode(bytes);
  }

  @override
  Future<void> writeText(String path, String content) async {
    await writeBytes(path, Uint8List.fromList(utf8.encode(content)));
  }

  @override
  Future<Uint8List?> readBytes(String path) async => _files[path];

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    _files[path] = bytes;
    _modified[path] = DateTime.now();
  }

  @override
  Future<bool> exists(String path) async => _files.containsKey(path);

  @override
  Future<void> delete(String path) async {
    _files.remove(path);
    _modified.remove(path);
  }

  @override
  Future<void> deleteTree(String prefix) async {
    _files.removeWhere((path, _) => path == prefix || path.startsWith('$prefix/'));
    _modified.removeWhere((path, _) => path == prefix || path.startsWith('$prefix/'));
  }

  @override
  Future<List<CacheFileInfo>> listFiles(String prefix) async {
    return [
      for (final entry in _files.entries)
        if (entry.key == prefix || entry.key.startsWith('$prefix/'))
          CacheFileInfo(
            path: entry.key,
            size: entry.value.length,
            modified: _modified[entry.key] ?? DateTime.now(),
          ),
    ];
  }

  @override
  Future<int> treeSize(String prefix) async {
    final files = await listFiles(prefix);
    var total = 0;
    for (final f in files) {
      total += f.size;
    }
    return total;
  }
}
