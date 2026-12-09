import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';

import 'chat_api.dart';

class ChatStorage {
  final _secure = const FlutterSecureStorage();
  late final _database = _open();

  Future<Database> _open() async => openDatabase(
    '${await getDatabasesPath()}/chat.db',
    version: 3,
    onUpgrade: (db, old, _) async {
      if (old < 2) await _createCache(db);
      if (old < 3) await _createOutbox(db);
    },
    onCreate: (db, _) async {
      await db.execute('''
      CREATE TABLE drafts (
        username TEXT NOT NULL,
        channel TEXT NOT NULL,
        body TEXT NOT NULL,
        PRIMARY KEY (username, channel)
      )
    ''');
      await _createCache(db);
      await _createOutbox(db);
    },
  );

  Future<void> _createOutbox(Database db) => db.execute('''
    CREATE TABLE outbox (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      username TEXT NOT NULL,
      channel TEXT NOT NULL,
      body TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'queued'
    )
  ''');

  Future<void> enqueue(String user, String channel, String body) async {
    await (await _database).transaction((tx) async {
      await tx.insert('outbox', {
        'username': user,
        'channel': channel,
        'body': body,
      });
      await tx.delete(
        'drafts',
        where: 'username = ? AND channel = ?',
        whereArgs: [user, channel],
      );
    });
  }

  Future<List<Map<String, Object?>>> pending(String user) async =>
      (await _database).query(
        'outbox',
        where: 'username = ?',
        whereArgs: [user],
        orderBy: 'id',
      );

  Future<void> mark(int id, String status) async {
    await (await _database).update(
      'outbox',
      {'status': status},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> removePending(int id) async {
    await (await _database).delete('outbox', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> recoverPending(String user) async {
    await (await _database).update(
      'outbox',
      {'status': 'uncertain'},
      where: "username = ? AND status = 'sending'",
      whereArgs: [user],
    );
  }

  Future<void> clearPending(String user) async {
    await (await _database).delete(
      'outbox',
      where: 'username = ?',
      whereArgs: [user],
    );
  }

  Future<void> _createCache(Database db) => db.execute('''
    CREATE TABLE cache (
      username TEXT NOT NULL,
      cache_key TEXT NOT NULL,
      body TEXT NOT NULL,
      updated INTEGER NOT NULL,
      PRIMARY KEY (username, cache_key)
    )
  ''');

  Future<String?> readCache(String user, String key) async {
    final rows = await (await _database).query(
      'cache',
      where: 'username = ? AND cache_key = ?',
      whereArgs: [user, key],
    );
    return rows.isEmpty ? null : rows.first['body'] as String;
  }

  Future<void> writeCache(String user, String key, String body) async {
    await (await _database).transaction((tx) async {
      await tx.insert('cache', {
        'username': user,
        'cache_key': key,
        'body': body,
        'updated': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final kind = key.startsWith('thumb:') ? 'thumb:%' : 'chat:%';
      if (key != 'channels') {
        await tx.rawDelete(
          '''
          DELETE FROM cache WHERE rowid IN (
            SELECT rowid FROM cache WHERE username = ? AND cache_key LIKE ?
            ORDER BY updated DESC, rowid DESC LIMIT -1 OFFSET 50
          )
        ''',
          [user, kind],
        );
      }
    });
  }

  Future<void> clearCache(String user) async {
    await (await _database).delete(
      'cache',
      where: 'username = ?',
      whereArgs: [user],
    );
  }

  Future<Session?> session() async {
    final raw = await _secure.read(key: 'session');
    if (raw == null) return null;
    final data = jsonDecode(raw);
    return Session(data['user'] as String, data['token'] as String);
  }

  Future<void> saveSession(Session value) => _secure.write(
    key: 'session',
    value: jsonEncode({'user': value.user, 'token': value.token}),
  );

  Future<void> clearSession() => _secure.delete(key: 'session');

  Future<String> draft(String user, String channel) async {
    final rows = await (await _database).query(
      'drafts',
      where: 'username = ? AND channel = ?',
      whereArgs: [user, channel],
    );
    return rows.isEmpty ? '' : rows.first['body'] as String;
  }

  Future<void> saveDraft(String user, String channel, String body) async {
    final db = await _database;
    if (body.isEmpty) {
      await db.delete(
        'drafts',
        where: 'username = ? AND channel = ?',
        whereArgs: [user, channel],
      );
    } else {
      await db.insert('drafts', {
        'username': user,
        'channel': channel,
        'body': body,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> clearDrafts(String user) async {
    await (await _database).delete(
      'drafts',
      where: 'username = ?',
      whereArgs: [user],
    );
  }
}
