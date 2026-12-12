import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/account_store.dart';
import '../data/chat_gateway.dart';
import '../data/draft_store.dart';
import '../data/local_notifier.dart';
import '../data/media_cache.dart';
import '../data/session_store.dart';
import '../domain/chat_exception.dart';

class SessionController extends ChangeNotifier {
  SessionController({
    required this.gateway,
    required this.store,
    required this.drafts,
    required this.account,
    required this.media,
    required this.notifier,
  });

  final ChatGateway gateway;
  final SessionStore store;
  final DraftStore drafts;
  final AccountStore account;
  final MediaCache media;
  final LocalNotifier notifier;

  String? user;
  String? token;
  int epoch = 0;
  bool restoring = true;
  bool busy = false;
  ChatErrorKind? loginError;
  bool _ending = false;
  bool _disposed = false;

  Future<void> restore() async {
    final saved = await store.read();
    if (saved != null) {
      user = saved.user;
      token = saved.token;
    }
    restoring = false;
    _notify();
  }

  Future<void> login(String name, String password) async {
    if (busy || _ending) return;
    busy = true;
    loginError = null;
    _notify();
    try {
      final nextToken = await gateway.login(name, password);
      await store.write(token: nextToken, user: name);
      token = nextToken;
      user = name;
    } on ChatException catch (error) {
      loginError = error.kind == ChatErrorKind.unauthorized
          ? ChatErrorKind.credentials
          : error.kind;
    } finally {
      busy = false;
      _notify();
    }
  }

  void logout() => endSession(tellServer: true);

  void endSession({bool tellServer = false}) {
    if (_ending || (token == null && user == null)) return;
    _ending = true;
    final oldToken = token;
    final oldUser = user;
    token = null;
    user = null;
    epoch++;
    loginError = null;
    _notify();
    unawaited(_finishEnd(oldToken, oldUser, tellServer));
  }

  Future<void> _finishEnd(
    String? oldToken,
    String? oldUser,
    bool tellServer,
  ) async {
    try {
      await store.clear();
      if (oldUser != null) {
        await drafts.clearUser(oldUser);
        if (tellServer) {
          await account.clearUser(oldUser);
          await media.clearUser(oldUser);
          await notifier.cancelAll();
        }
      }
      if (tellServer && oldToken != null) {
        try {
          await gateway.logout(oldToken);
        } catch (_) {}
      }
    } finally {
      _ending = false;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
