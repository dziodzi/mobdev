import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'chat.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LabApp());
}

class LabApp extends StatefulWidget {
  const LabApp({super.key});
  @override
  State<LabApp> createState() => _LabAppState();
}

class _LabAppState extends State<LabApp> {
  final store = ChatStore();
  @override
  void initState() {
    super.initState();
    store.init();
  }

  @override
  void dispose() {
    store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) => MaterialApp(
      title: 'Чат — лабораторная №4',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: !store.initialized
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : !store.loggedIn
          ? LoginScreen(store: store)
          : ChatHome(store: store),
    ),
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.store});
  final ChatStore store;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final name = TextEditingController(), password = TextEditingController();
  bool busy = false;
  @override
  void dispose() {
    name.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Вход в чат')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.forum, size: 60),
              const SizedBox(height: 16),
              const Text('Лабораторная №4', style: TextStyle(fontSize: 24)),
              const SizedBox(height: 20),
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Имя пользователя',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Пароль',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              if (widget.store.error != null)
                Text(
                  widget.store.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        setState(() => busy = true);
                        await widget.store.login(
                          name.text.trim(),
                          password.text,
                        );
                        if (mounted) setState(() => busy = false);
                      },
                child: Text(busy ? 'Вход...' : 'Войти'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Регистрация: faerytea.name/adduser.html',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ChatHome extends StatefulWidget {
  const ChatHome({super.key, required this.store});
  final ChatStore store;
  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> {
  String? selected;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = widget.store.takePendingChannel();
      if (pending != null && mounted) _select(pending);
    });
  }

  void _select(String c) {
    setState(() => selected = c);
    widget.store.openChannel(c);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 650;
    if (widget.store.pendingChannel != null) {
      final p = widget.store.takePendingChannel();
      if (p != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _select(p);
        });
      }
    }
    final list = ChannelList(
      store: widget.store,
      onSelect: _select,
      selected: selected,
    );
    return PopScope(
      canPop: selected == null || wide,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selected != null) {
          setState(() => selected = null);
          widget.store.activeChannel = null;
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(selected != null && !wide ? selected! : 'Каналы'),
          leading: selected != null && !wide
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () {
                    setState(() => selected = null);
                    widget.store.activeChannel = null;
                  },
                )
              : null,
          actions: [
            IconButton(
              tooltip: 'Обновить',
              onPressed: widget.store.checkUpdates,
              icon: const Icon(Icons.refresh),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'notify') widget.store.enableNotifications();
                if (v == 'logout') widget.store.logout();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'notify',
                  child: Text('Включить уведомления'),
                ),
                const PopupMenuItem(value: 'logout', child: Text('Выйти')),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            if (widget.store.error != null)
              MaterialBanner(
                content: Text(widget.store.error!),
                actions: [
                  TextButton(
                    onPressed: widget.store.checkUpdates,
                    child: const Text('Повторить'),
                  ),
                ],
              ),
            if (widget.store.refreshing)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: wide
                  ? Row(
                      children: [
                        SizedBox(width: 290, child: list),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: selected == null
                              ? const Center(child: Text('Выберите канал'))
                              : ChatView(
                                  key: ValueKey(selected),
                                  store: widget.store,
                                  channel: selected!,
                                ),
                        ),
                      ],
                    )
                  : selected == null
                  ? list
                  : ChatView(
                      key: ValueKey(selected),
                      store: widget.store,
                      channel: selected!,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChannelList extends StatelessWidget {
  const ChannelList({
    super.key,
    required this.store,
    required this.onSelect,
    required this.selected,
  });
  final ChatStore store;
  final ValueChanged<String> onSelect;
  final String? selected;
  @override
  Widget build(BuildContext context) => store.channels.isEmpty
      ? Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Нет сохранённых каналов'),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: store.checkUpdates,
                child: const Text('Загрузить'),
              ),
            ],
          ),
        )
      : ListView.builder(
          itemCount: store.channels.length,
          itemBuilder: (context, i) {
            final c = store.channels[i], count = store.unread[c] ?? 0;
            return ListTile(
              selected: selected == c,
              title: Text(c),
              subtitle: Text(
                store.loaded.contains(c)
                    ? '${store.messages[c]?.length ?? 0} сообщений в кэше'
                    : 'Этот чат ещё не загружен',
              ),
              leading: const CircleAvatar(child: Icon(Icons.tag)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (count > 0)
                    Badge(
                      label: Text('$count'),
                      child: const Icon(Icons.mark_chat_unread),
                    ),
                  IconButton(
                    tooltip: store.quiet.contains(c)
                        ? 'Включить уведомления'
                        : 'Тихий режим',
                    icon: Icon(
                      store.quiet.contains(c)
                          ? Icons.notifications_off
                          : Icons.notifications_active,
                    ),
                    onPressed: () =>
                        store.setQuiet(c, !store.quiet.contains(c)),
                  ),
                ],
              ),
              onTap: () => onSelect(c),
            );
          },
        );
}

class ChatView extends StatefulWidget {
  const ChatView({super.key, required this.store, required this.channel});
  final ChatStore store;
  final String channel;
  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final text = TextEditingController(), scroll = ScrollController();
  bool atEnd = true;
  int lastCount = 0;
  @override
  void initState() {
    super.initState();
    text.text = widget.store.drafts[widget.channel] ?? '';
    scroll.addListener(_scroll);
  }

  void _scroll() {
    if (!scroll.hasClients) return;
    final isEnd = scroll.position.maxScrollExtent - scroll.offset < 40;
    if (isEnd != atEnd) {
      setState(() => atEnd = isEnd);
      widget.store.setAtBottom(widget.channel, isEnd);
    }
  }

  @override
  void dispose() {
    scroll.removeListener(_scroll);
    scroll.dispose();
    text.dispose();
    super.dispose();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.animateTo(
          scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
    widget.store.setAtBottom(widget.channel, true);
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.store.messages[widget.channel] ?? [];
    final outgoing = widget.store.queue
        .where((e) => e.channel == widget.channel)
        .toList();
    final count = items.length + outgoing.length;
    if (count != lastCount) {
      lastCount = count;
      if (atEnd) _toEnd();
    }
    final loaded = widget.store.loaded.contains(widget.channel);
    return Column(
      children: [
        if (loaded)
          Row(
            children: [
              TextButton.icon(
                onPressed:
                    widget.store.updating.contains(widget.channel) ||
                        widget.store.olderEnd.contains(widget.channel)
                    ? null
                    : () async {
                        final beforeMax = scroll.hasClients
                            ? scroll.position.maxScrollExtent
                            : 0.0;
                        final beforeOffset = scroll.hasClients
                            ? scroll.offset
                            : 0.0;
                        await widget.store.older(widget.channel);
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (scroll.hasClients) {
                            scroll.jumpTo(
                              beforeOffset +
                                  scroll.position.maxScrollExtent -
                                  beforeMax,
                            );
                          }
                        });
                      },
                icon: const Icon(Icons.history),
                label: const Text('Загрузить старые'),
              ),
              const Spacer(),
              if (widget.store.updating.contains(widget.channel))
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
            ],
          ),
        Expanded(
          child: !loaded
              ? const Center(child: Text('Этот чат ещё не загружен'))
              : Stack(
                  children: [
                    ListView.builder(
                      controller: scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: count,
                      itemBuilder: (context, i) => i < items.length
                          ? MessageTile(message: items[i], store: widget.store)
                          : OutgoingTile(
                              item: outgoing[i - items.length],
                              store: widget.store,
                            ),
                    ),
                    if (!atEnd &&
                        (widget.store.unread[widget.channel] ?? 0) > 0)
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: FilledButton.icon(
                          onPressed: _toEnd,
                          icon: const Icon(Icons.arrow_downward),
                          label: const Text('Новые сообщения'),
                        ),
                      ),
                  ],
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: text,
                    minLines: 1,
                    maxLines: 4,
                    onChanged: (v) => widget.store.setDraft(widget.channel, v),
                    decoration: const InputDecoration(
                      hintText: 'Сообщение',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Отправить',
                  onPressed: () {
                    final value = text.text;
                    if (value.trim().isEmpty) return;
                    widget.store.enqueue(widget.channel, value);
                    text.clear();
                    _toEnd();
                  },
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class MessageTile extends StatelessWidget {
  const MessageTile({super.key, required this.message, required this.store});
  final ChatMessage message;
  final ChatStore store;
  @override
  Widget build(BuildContext context) {
    final own = message.from == store.user;
    return Align(
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: Card(
        color: own ? Theme.of(context).colorScheme.primaryContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.from,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                if (message.text.isNotEmpty) Text(message.text),
                if (message.image.isNotEmpty)
                  CachedPicture(store: store, path: message.image),
                Text(
                  '#${message.id}',
                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CachedPicture extends StatefulWidget {
  const CachedPicture({super.key, required this.store, required this.path});
  final ChatStore store;
  final String path;
  @override
  State<CachedPicture> createState() => _CachedPictureState();
}

class _CachedPictureState extends State<CachedPicture> {
  File? thumb;
  @override
  void initState() {
    super.initState();
    widget.store.cacheImage(widget.path, thumbnail: true).then((f) {
      if (mounted) setState(() => thumb = f);
    });
  }

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PictureScreen(store: widget.store, path: widget.path),
      ),
    ),
    child: thumb == null
        ? const SizedBox(
            width: 180,
            height: 100,
            child: Center(child: Text('Миниатюра недоступна')),
          )
        : Image.file(thumb!, width: 180, height: 140, fit: BoxFit.cover),
  );
}

class PictureScreen extends StatefulWidget {
  const PictureScreen({super.key, required this.store, required this.path});
  final ChatStore store;
  final String path;
  @override
  State<PictureScreen> createState() => _PictureScreenState();
}

class _PictureScreenState extends State<PictureScreen> {
  File? file;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    widget.store.cacheImage(widget.path, thumbnail: false).then((f) {
      if (mounted) {
        setState(() {
          file = f;
          loading = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Изображение')),
    body: Center(
      child: loading
          ? const CircularProgressIndicator()
          : file == null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Для загрузки полного изображения нужен интернет'),
                TextButton(
                  onPressed: () {
                    setState(() => loading = true);
                    widget.store.cacheImage(widget.path, thumbnail: false).then(
                      (f) {
                        if (mounted) {
                          setState(() {
                            file = f;
                            loading = false;
                          });
                        }
                      },
                    );
                  },
                  child: const Text('Повторить'),
                ),
              ],
            )
          : InteractiveViewer(child: Image.file(file!)),
    ),
  );
}

class OutgoingTile extends StatelessWidget {
  const OutgoingTile({super.key, required this.item, required this.store});
  final Outgoing item;
  final ChatStore store;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.text),
              Text(switch (item.state) {
                'queued' => 'В очереди',
                'sending' => 'Отправляется',
                _ => 'Не удалось подтвердить отправку',
              }, style: const TextStyle(fontSize: 12)),
              if (item.state != 'sending')
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (item.state == 'queued')
                      TextButton(
                        onPressed: () => _edit(context),
                        child: const Text('Изменить'),
                      ),
                    if (item.state == 'uncertain')
                      TextButton(
                        onPressed: () => _retry(context),
                        child: const Text('Повторить'),
                      ),
                    TextButton(
                      onPressed: () => store.removeOutgoing(item),
                      child: const Text('Убрать'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    ),
  );
  Future<void> _edit(BuildContext context) async {
    final controller = TextEditingController(text: item.text);
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Изменить сообщение'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, controller.text),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (value != null && value.trim().isNotEmpty) {
      store.editOutgoing(item, value.trim());
    }
    controller.dispose();
  }

  Future<void> _retry(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Повторить отправку?'),
        content: const Text(
          'Сервер мог уже принять сообщение. Проверьте переписку: повтор может создать дубль.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Повторить'),
          ),
        ],
      ),
    );
    if (ok == true) store.retryOutgoing(item);
  }
}
