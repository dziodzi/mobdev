import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

typedef Json = Map<String, dynamic>;

/// Each row is an atomic snapshot of one room, including its outbox.
abstract interface class Cache {
  Future<Map<String, Json>> read(String account);
  Future<void> put(String account, String key, Json value);
  Future<void> clear(String account);
  Future<Uint8List?> image(String account, String key);
  Future<void> storeImage(String account, String key, Uint8List bytes);
}

class LocalCache implements Cache {
  final Database db;
  final int imageLimit;
  LocalCache(this.db, {this.imageLimit = 24 * 1024 * 1024});

  static Future<LocalCache> open() async {
    final path = await getDatabasesPath();
    return LocalCache(
      await openDatabase(
        '$path/channels4.db',
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE state (owner TEXT, name TEXT, data TEXT, PRIMARY KEY(owner,name))',
          );
          await db.execute(
            'CREATE TABLE images (owner TEXT, name TEXT, data BLOB, UNIQUE(owner,name))',
          );
        },
      ),
    );
  }

  @override
  Future<Map<String, Json>> read(String account) async {
    final rows = await db.query(
      'state',
      where: 'owner=?',
      whereArgs: [account],
    );
    return {
      for (final row in rows)
        row['name'] as String: jsonDecode(row['data'] as String) as Json,
    };
  }

  @override
  Future<void> put(String account, String key, Json value) async {
    await db.insert('state', {
      'owner': account,
      'name': key,
      'data': jsonEncode(value),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> clear(String account) => db.transaction((txn) async {
    for (final table in ['state', 'images']) {
      await txn.delete(table, where: 'owner=?', whereArgs: [account]);
    }
  });
  @override
  Future<Uint8List?> image(String account, String key) async {
    final rows = await db.query(
      'images',
      columns: ['data'],
      where: 'owner=? AND name=?',
      whereArgs: [account, key],
    );
    return rows.firstOrNull?['data'] as Uint8List?;
  }

  @override
  Future<void> storeImage(String account, String key, Uint8List bytes) async {
    if (bytes.length > imageLimit) return;
    await db.transaction((txn) async {
      await txn.insert('images', {
        'owner': account,
        'name': key,
        'data': bytes,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.rawDelete(
        '''
        DELETE FROM images WHERE rowid IN (
          SELECT id FROM (
            SELECT rowid AS id, SUM(length(data)) OVER (ORDER BY rowid DESC) AS total
            FROM images WHERE owner=?
          ) WHERE total>?
        )
      ''',
        [account, imageLimit],
      );
    });
  }
}
