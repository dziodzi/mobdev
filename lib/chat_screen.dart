import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'chat_api.dart';
import 'chat_storage.dart';
import 'outbox.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen(
    this.api,
    this.storage,
    this.session,
    this.channel,
    this.outbox, {
    super.key,
  });
  final ChatApi api;
  final ChatStorage storage;
  final Session session;
  final String channel;
  final Outbox outbox;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _messages = <int, Message>{};
  bool _loading = false;
  bool _sending = false;
  bool _hasOlder = false;
  bool _ready = false;
  String? _error;
  bool _cached = false;
  List<Map<String, Object?>> _pending = [];
  int _sent = 0;
  int _pendingRequest = 0;
  bool _refreshAfterLoad = false;
  final _thumbnails = <String, Future<Uint8List>>{};

  String get _cacheKey => 'chat:${widget.channel}';

  Future<Uint8List> _thumbnail(String path) async {
    final user = widget.session.user;
    final key = 'thumb:$path';
    final saved = await widget.storage.readCache(user, key);
    if (saved != null) return base64Decode(saved);
    final response = await http
        .get(widget.api.image(path))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) throw ApiError(response.statusCode);
    if (mounted && response.bodyBytes.length <= 256 * 1024) {
      await widget.storage.writeCache(
        user,
        key,
        base64Encode(response.bodyBytes),
      );
    }
    return response.bodyBytes;
  }

  @override
  void initState() {
    super.initState();
    _sent = widget.outbox.sent;
    widget.outbox.addListener(_updatePending);
    _updatePending();
    _restoreDraft();
    _load();
  }

  Future<void> _restoreDraft() async {
    try {
      final draft = await widget.storage.draft(
        widget.session.user,
        widget.channel,
      );
      if (mounted) _input.text = draft;
    } catch (_) {
      if (mounted) _notice('Не удалось открыть черновик');
    } finally {
      if (mounted) setState(() => _ready = true);
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _saveDraft(String text) async {
    try {
      await widget.storage.saveDraft(widget.session.user, widget.channel, text);
    } catch (_) {
      if (mounted) _notice('Не удалось сохранить черновик');
    }
  }

  Future<void> _load({bool older = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!older && _messages.isEmpty) {
        final saved = await widget.storage.readCache(
          widget.session.user,
          _cacheKey,
        );
        if (!mounted) return;
        if (saved != null) {
          final rows = jsonDecode(saved) as List;
          setState(() {
            _cached = true;
            for (final row in rows) {
              final message = Message(Map<String, dynamic>.from(row as Map));
              _messages[message.id] = message;
            }
            _hasOlder = rows.length >= 20;
          });
        }
      }
      final before = older && _messages.isNotEmpty
          ? _messages.keys.reduce((a, b) => a < b ? a : b)
          : null;
      final page = await widget.api.history(widget.channel, before: before);
      if (!mounted) return;
      setState(() {
        final firstPage = _messages.isEmpty;
        for (final message in page) {
          _messages[message.id] = message;
        }
        if (firstPage || older) _hasOlder = page.length == 20;
        _cached = true;
      });
      final saved = _messages.values.toList()
        ..sort((a, b) => b.id.compareTo(a.id));
      await widget.storage.writeCache(
        widget.session.user,
        _cacheKey,
        jsonEncode(saved.take(200).map((message) => message.toJson()).toList()),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = _cached
              ? 'Показана сохранённая история. Нажмите «Обновить».'
              : 'Этот чат ещё не загружен. Нажмите «Обновить».',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_refreshAfterLoad) {
          _refreshAfterLoad = false;
          _load();
        }
      }
    }
  }

  Future<void> _updatePending() async {
    final request = ++_pendingRequest;
    try {
      final rows = await widget.outbox.pending();
      if (!mounted || request != _pendingRequest) return;
      setState(
        () => _pending = rows
            .where((row) => row['channel'] == widget.channel)
            .toList()
            .reversed
            .toList(),
      );
      if (_sent != widget.outbox.sent) {
        _sent = widget.outbox.sent;
        if (_loading) {
          _refreshAfterLoad = true;
        } else {
          _load();
        }
      }
    } catch (_) {
      if (mounted) _notice('Не удалось открыть очередь');
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (_sending || text.isEmpty) return;
    setState(() => _sending = true);
    try {
      await widget.outbox.enqueue(widget.channel, text);
      if (!mounted) return;
      _input.clear();
    } catch (_) {
      if (mounted) _notice('Не удалось сохранить сообщение в очереди');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _pendingTile(Map<String, Object?> row) {
    final id = row['id'] as int;
    final status = row['status'];
    return ListTile(
      title: Text(row['body'] as String),
      subtitle: Text(switch (status) {
        'sending' => 'Отправляется',
        'uncertain' => 'Не удалось подтвердить отправку',
        _ => 'В очереди',
      }),
      trailing: status == 'sending'
          ? null
          : PopupMenuButton<String>(
              onSelected: (action) async {
                if (action == 'remove') {
                  await widget.outbox.remove(id);
                  return;
                }
                final retry = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Повторить отправку?'),
                    content: const Text(
                      'Сначала проверьте историю. Сервер мог принять сообщение, и повтор может создать дубль.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Отмена'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                );
                if (mounted && retry == true) await widget.outbox.retry(id);
              },
              itemBuilder: (context) => [
                if (status == 'uncertain')
                  const PopupMenuItem(value: 'retry', child: Text('Повторить')),
                const PopupMenuItem(
                  value: 'remove',
                  child: Text('Убрать из очереди'),
                ),
              ],
            ),
    );
  }

  void _showImage(String path) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) {
          return Scaffold(
            appBar: AppBar(title: const Text('Изображение')),
            body: Center(
              child: InteractiveViewer(
                child: Image.network(
                  widget.api.image(path, full: true).toString(),
                  errorBuilder: (_, _, _) => const Text(
                    'Для загрузки полной картинки нужен интернет.',
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    widget.outbox.removeListener(_updatePending);
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final messages = _messages.values.toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.channel),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            onPressed: _loading
                ? null
                : () {
                    _thumbnails.clear();
                    _load();
                  },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_loading) const LinearProgressIndicator(),
            if (_error != null) Text(_error!),
            if (_hasOlder)
              TextButton(
                onPressed: _loading ? null : () => _load(older: true),
                child: const Text('Загрузить старые сообщения'),
              ),
            Expanded(
              child: messages.isEmpty && _pending.isEmpty
                  ? Center(
                      child: Text(
                        _loading || _error != null ? '' : 'Сообщений пока нет',
                      ),
                    )
                  : ListView.builder(
                      reverse: true,
                      itemCount: messages.length + _pending.length,
                      itemBuilder: (context, index) {
                        if (index < _pending.length) {
                          return _pendingTile(_pending[index]);
                        }
                        final message = messages[index - _pending.length];
                        final image = message.image;
                        return ListTile(
                          title: Text(message.author),
                          subtitle: image == null
                              ? Text(message.text ?? '')
                              : Align(
                                  alignment: Alignment.centerLeft,
                                  child: InkWell(
                                    onTap: () => _showImage(image),
                                    child: FutureBuilder<Uint8List>(
                                      future: _thumbnails.putIfAbsent(
                                        image,
                                        () => _thumbnail(image),
                                      ),
                                      builder: (context, snapshot) {
                                        final bytes = snapshot.data;
                                        return bytes == null
                                            ? const Icon(Icons.image_outlined)
                                            : Image.memory(bytes, height: 96);
                                      },
                                    ),
                                  ),
                                ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: _ready && !_sending,
                      onChanged: _saveDraft,
                      decoration: const InputDecoration(labelText: 'Сообщение'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Отправить',
                    onPressed: _ready && !_sending ? _send : null,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
