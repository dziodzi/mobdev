import 'dart:convert';

import 'package:flutter/material.dart';

import 'chat_api.dart';
import 'chat_screen.dart';
import 'chat_storage.dart';
import 'outbox.dart';

void main() => runApp(
  const MaterialApp(debugShowCheckedModeBanner: false, home: ChatHome()),
);

class ChatHome extends StatefulWidget {
  const ChatHome({super.key});

  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> {
  final _api = ChatApi();
  final _storage = ChatStorage();
  final _user = TextEditingController();
  final _password = TextEditingController();
  Session? _session;
  Outbox? _outbox;
  Future<List<String>>? _channels;
  List<String>? _savedChannels;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final session = await _storage.session();
      if (mounted && session != null) _start(session);
    } catch (_) {
      _error = 'Не удалось восстановить вход';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _start(Session session) {
    _session = session;
    _outbox = Outbox(_api, _storage, session, () {
      if (!mounted || !identical(_session, session)) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _logout(expired: true);
    });
    _channels = _loadChannels(session);
  }

  Future<List<String>> _loadChannels(Session session) async {
    final cached = await _storage.readCache(session.user, 'channels');
    if (mounted && identical(_session, session) && cached != null) {
      setState(() => _savedChannels = List<String>.from(jsonDecode(cached)));
    }
    final channels = await _api.channels();
    if (identical(_session, session)) {
      await _storage.writeCache(session.user, 'channels', jsonEncode(channels));
      if (mounted && identical(_session, session)) {
        setState(() => _savedChannels = channels);
      }
    }
    return channels;
  }

  Future<void> _login() async {
    final user = _user.text.trim();
    final password = _password.text;
    if (_busy) return;
    if (user.isEmpty || password.isEmpty) {
      setState(() => _error = 'Введите имя и пароль');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = await _api.login(user, password);
      await _storage.saveSession(session);
      if (!mounted) return;
      _password.clear();
      _start(session);
    } catch (error) {
      _error = error is ApiError
          ? ([400, 401, 403].contains(error.status)
                ? 'Проверьте имя и пароль'
                : 'Ошибка сервера (${error.status})')
          : 'Не удалось войти. Проверьте сеть и попробуйте снова.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout({bool expired = false}) async {
    final session = _session;
    if (session == null || _busy) return;
    _outbox?.dispose();
    _outbox = null;
    setState(() {
      _busy = true;
      _session = null;
      _channels = null;
      _savedChannels = null;
      _error = expired ? 'Сеанс закончился. Войдите снова.' : null;
    });
    try {
      await _storage.clearSession();
      if (!expired) await _storage.clearDrafts(session.user);
      if (!expired) await _storage.clearCache(session.user);
      if (!expired) await _storage.clearPending(session.user);
    } catch (_) {
      _error = 'Не удалось очистить локальные данные';
    }
    try {
      if (!expired) await _api.logout(session);
    } catch (_) {
      // The local session is already closed.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _outbox?.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Вход')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                controller: _user,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: 'Имя'),
              ),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Пароль'),
              ),
              if (_error != null) Text(_error!),
              if (_busy) const LinearProgressIndicator(),
              FilledButton(
                onPressed: _busy ? null : _login,
                child: const Text('Войти'),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Каналы'),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            onPressed: () => setState(() => _channels = _loadChannels(session)),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Выйти',
            onPressed: () => _logout(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<String>>(
          future: _channels,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done &&
                _savedChannels == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError && _savedChannels == null) {
              return const Center(
                child: Text('Не удалось загрузить каналы. Нажмите «Обновить».'),
              );
            }
            final channels = snapshot.data ?? _savedChannels ?? [];
            if (channels.isEmpty) {
              return const Center(child: Text('Каналов пока нет'));
            }
            return Column(
              children: [
                if (snapshot.hasError)
                  const Text(
                    'Сохранённые каналы. Нажмите «Обновить» для повтора.',
                  ),
                if (snapshot.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(),
                Expanded(
                  child: ListView.builder(
                    itemCount: channels.length,
                    itemBuilder: (context, i) {
                      final channel = channels[i];
                      return ListTile(
                        title: Text(channel),
                        onTap: () {
                          final navigator = Navigator.of(context);
                          navigator.push(
                            MaterialPageRoute<void>(
                              builder: (_) => ChatScreen(
                                _api,
                                _storage,
                                session,
                                channel,
                                _outbox!,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
