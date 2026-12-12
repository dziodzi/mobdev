import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'chat_api.dart';

abstract class MediaCache {
  Future<File?> thumbFile(String user, String link);

  Future<File?> imageFile(String user, String link);

  Future<void> ensureThumb(String user, String link);

  Future<void> ensureImage(String user, String link);

  Future<void> clearUser(String user);
}

class FileMediaCache implements MediaCache {
  FileMediaCache({http.Client? client, Directory? root})
    : _client = client ?? http.Client(),
      _rootOverride = root;

  final http.Client _client;
  final Directory? _rootOverride;
  Future<void> _queue = Future<void>.value();

  @override
  Future<File?> thumbFile(String user, String link) =>
      _existing(user, 'thumb', link);

  @override
  Future<File?> imageFile(String user, String link) =>
      _existing(user, 'img', link);

  @override
  Future<void> ensureThumb(String user, String link) =>
      _download(user, 'thumb', link);

  @override
  Future<void> ensureImage(String user, String link) =>
      _download(user, 'img', link);

  @override
  Future<void> clearUser(String user) {
    return _enqueue(() async {
      final dir = Directory(await _userRoot(user));
      if (await dir.exists()) await dir.delete(recursive: true);
    });
  }

  Future<File?> _existing(String user, String folder, String link) async {
    final file = await _file(user, folder, link);
    return await file.exists() ? file : null;
  }

  Future<void> _download(String user, String folder, String link) {
    return _enqueue(() async {
      final file = await _file(user, folder, link);
      if (await file.exists()) return;
      await file.parent.create(recursive: true);
      final response = await _client
          .get(Uri.parse(chatMediaUrl(folder, link)))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) return;
      await file.writeAsBytes(response.bodyBytes, flush: true);
      await _trim(user);
    });
  }

  Future<File> _file(String user, String folder, String link) async {
    final safe = link.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File('${await _userRoot(user)}/$folder/$safe');
  }

  Future<String> _userRoot(String user) async {
    final root = _rootOverride ?? await getApplicationCacheDirectory();
    return '${root.path}/media/${Uri.encodeComponent(user)}';
  }

  Future<void> _trim(String user) async {
    final dir = Directory(await _userRoot(user));
    if (!await dir.exists()) return;
    final files = <File>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) files.add(entity);
    }
    var total = 0;
    final sized = <({File file, int size, DateTime time})>[];
    for (final file in files) {
      final stat = await file.stat();
      total += stat.size;
      sized.add((file: file, size: stat.size, time: stat.modified));
    }
    if (total <= 30 * 1024 * 1024) return;
    sized.sort((a, b) => a.time.compareTo(b.time));
    for (final item in sized) {
      if (total <= 30 * 1024 * 1024) break;
      await item.file.delete();
      total -= item.size;
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final done = _queue.then((_) => action());
    _queue = done.catchError((Object _) {});
    return done;
  }
}
