import 'dart:async';

import 'package:flutter/widgets.dart';

import 'chat_api.dart';
import 'chat_storage.dart';

class Outbox extends ChangeNotifier with WidgetsBindingObserver {
  Outbox(this.api, this.storage, this.session, this.onExpired) {
    WidgetsBinding.instance.addObserver(this);
    _ready = storage.recoverPending(session.user);
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => flush());
    unawaited(flush());
  }

  final ChatApi api;
  final ChatStorage storage;
  final Session session;
  final VoidCallback onExpired;
  late final Future<void> _ready;
  late final Timer _timer;
  bool _closed = false;
  bool _running = false;
  int sent = 0;

  Future<List<Map<String, Object?>>> pending() async {
    await _ready;
    return storage.pending(session.user);
  }

  Future<void> enqueue(String channel, String body) async {
    await _ready;
    await storage.enqueue(session.user, channel, body);
    if (_closed) return;
    notifyListeners();
    unawaited(flush());
  }

  Future<void> flush() async {
    if (_closed ||
        _running ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _running = true;
    try {
      final rows = await pending();
      if (_closed || !rows.any((row) => row['status'] == 'queued')) return;
      // Check reachability with a read before attempting any write.
      await api.channels();
      final blocked = <String>{};
      for (final row in rows) {
        if (_closed ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
          return;
        }
        final channel = row['channel'] as String;
        if (blocked.contains(channel)) continue;
        if (row['status'] != 'queued') {
          blocked.add(channel);
          continue;
        }
        final id = row['id'] as int;
        await storage.mark(id, 'sending');
        if (_closed) return;
        notifyListeners();
        try {
          await api.send(session, channel, row['body'] as String);
          await storage.removePending(id);
          sent++;
        } catch (error) {
          final expired =
              error is ApiError && [401, 403].contains(error.status);
          await storage.mark(id, expired ? 'queued' : 'uncertain');
          blocked.add(channel);
          if (expired) {
            if (!_closed) onExpired();
            return;
          }
        }
        if (!_closed) notifyListeners();
      }
    } catch (_) {
      // An unreachable server leaves queued messages unchanged.
    } finally {
      _running = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> retry(int id) async {
    if (_running || _closed) return;
    await storage.mark(id, 'queued');
    if (_closed) return;
    notifyListeners();
    unawaited(flush());
  }

  Future<void> remove(int id) async {
    if (_running || _closed) return;
    await storage.removePending(id);
    if (!_closed) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(flush());
  }

  @override
  void dispose() {
    _closed = true;
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
