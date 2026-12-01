import 'package:shared_preferences/shared_preferences.dart';

String draftUserPrefix(String user) => 'draft:${Uri.encodeComponent(user)}:';

String draftKey(String user, String channel) =>
    '${draftUserPrefix(user)}${Uri.encodeComponent(channel)}';

abstract class DraftStore {
  Future<String?> read(String user, String channel);

  Future<void> write(String user, String channel, String text);

  Future<void> clearUser(String user);
}

class PreferencesDraftStore implements DraftStore {
  PreferencesDraftStore(this._prefs);

  final SharedPreferences _prefs;
  Future<void> _queue = Future<void>.value();

  @override
  Future<String?> read(String user, String channel) async =>
      _prefs.getString(draftKey(user, channel));

  @override
  Future<void> write(String user, String channel, String text) {
    final key = draftKey(user, channel);
    return _enqueue(() async {
      if (text.isEmpty) {
        await _prefs.remove(key);
      } else {
        await _prefs.setString(key, text);
      }
    });
  }

  @override
  Future<void> clearUser(String user) {
    final prefix = draftUserPrefix(user);
    return _enqueue(() async {
      final keys = _prefs
          .getKeys()
          .where((key) => key.startsWith(prefix))
          .toList();
      for (final key in keys) {
        await _prefs.remove(key);
      }
    });
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final done = _queue.then((_) => action());
    _queue = done.catchError((Object _) {});
    return done;
  }
}
