import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../data/chat_api.dart';
import '../domain/chat_exception.dart';
import '../domain/chat_message.dart';
import 'chat_error_text.dart';
import 'chats_controller.dart';
import 'image_page.dart';

class ThreadView extends StatefulWidget {
  const ThreadView({super.key, required this.chats, required this.channel});

  final ChatsController chats;
  final String channel;

  @override
  State<ThreadView> createState() => _ThreadViewState();
}

class _ThreadViewState extends State<ThreadView> {
  bool _loadingOlder = false;

  ChannelThread? get _thread => widget.chats.threadFor(widget.channel);

  @override
  void initState() {
    super.initState();
    _thread?.scroll.addListener(_loadIfAtTop);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadIfAtTop());
  }

  @override
  void dispose() {
    _thread?.scroll.removeListener(_loadIfAtTop);
    super.dispose();
  }

  Future<void> _loadIfAtTop() async {
    if (_loadingOlder || !mounted) return;
    final thread = _thread;
    if (thread == null ||
        !thread.scroll.hasClients ||
        !thread.hasOlder ||
        !thread.loaded ||
        thread.loadError != null) {
      return;
    }
    final position = thread.scroll.position;
    final atTop =
        position.maxScrollExtent <= 0 ||
        position.pixels >= position.maxScrollExtent - 64;
    if (!atTop) return;
    _loadingOlder = true;
    final started = await widget.chats.loadOlder(widget.channel);
    _loadingOlder = false;
    if (mounted && started) _loadIfAtTop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final thread = _thread;
    if (thread == null) return const SizedBox.shrink();
    final messages = thread.messages;
    return Column(
      children: [
        if (thread.loadError != null)
          MaterialBanner(
            content: Text(chatErrorText(l10n, thread.loadError!)),
            actions: [
              TextButton(
                onPressed: thread.loadFailedOlder && messages.isNotEmpty
                    ? () => widget.chats.loadOlder(widget.channel)
                    : () => widget.chats.loadLatest(widget.channel),
                child: Text(l10n.retry),
              ),
            ],
          ),
        if (thread.sendError != null)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                thread.sendError == ChatErrorKind.server
                    ? l10n.sendFailedServer
                    : l10n.sendFailedOffline,
              ),
            ),
          ),
        Expanded(
          child: messages.isEmpty && thread.loading
              ? const Center(child: CircularProgressIndicator())
              : messages.isEmpty && thread.loadError != null
              ? const SizedBox.shrink()
              : messages.isEmpty
              ? Center(child: Text(l10n.emptyMessages))
              : RefreshIndicator(
                  onRefresh: () => widget.chats.loadLatest(widget.channel),
                  child: ListView.builder(
                    controller: thread.scroll,
                    reverse: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: messages.length + (thread.loadingOlder ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index >= messages.length) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      final message = messages[messages.length - 1 - index];
                      return _MessageTile(
                        message: message,
                        onOpenImage: message.imageLink == null
                            ? null
                            : () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (context) => ImagePage(
                                      url: chatMediaUrl(
                                        'img',
                                        message.imageLink!,
                                      ),
                                    ),
                                  ),
                                );
                              },
                        onUnconfirmed:
                            message.outgoing == OutgoingStatus.unconfirmed
                            ? () => _resolveUnconfirmed(context, message)
                            : null,
                      );
                    },
                  ),
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: thread.input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(labelText: l10n.messageHint),
                  ),
                ),
                IconButton(
                  tooltip: l10n.send,
                  onPressed: thread.sending
                      ? null
                      : () => widget.chats.send(widget.channel),
                  icon: thread.sending
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _resolveUnconfirmed(
    BuildContext context,
    ChatMessage message,
  ) async {
    final l10n = AppLocalizations.of(context);
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.retrySendTitle),
        content: Text(l10n.retrySendWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'edit'),
            child: Text(l10n.returnToEditor),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'retry'),
            child: Text(l10n.retrySend),
          ),
        ],
      ),
    );
    if (!mounted || action == null || action == 'cancel') return;
    if (action == 'edit') {
      widget.chats.returnToEditor(widget.channel, message.id);
      return;
    }
    await widget.chats.retrySend(widget.channel, message.id);
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({
    required this.message,
    required this.onOpenImage,
    required this.onUnconfirmed,
  });

  final ChatMessage message;
  final VoidCallback? onOpenImage;
  final VoidCallback? onUnconfirmed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final status = switch (message.outgoing) {
      null => null,
      OutgoingStatus.sending => l10n.sending,
      OutgoingStatus.sent => l10n.sent,
      OutgoingStatus.unconfirmed => l10n.unconfirmed,
    };
    final caption = status == null ? message.from : '${message.from} · $status';
    return ListTile(
      onTap: onUnconfirmed,
      title: message.imageLink != null
          ? Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: l10n.openImage,
                child: InkWell(
                  onTap: onOpenImage,
                  child: Image.network(
                    chatMediaUrl('thumb', message.imageLink!),
                    height: 160,
                    errorBuilder: (_, _, _) => Text(l10n.imageLoadFailed),
                  ),
                ),
              ),
            )
          : Text(message.text ?? ''),
      subtitle: Text(caption),
    );
  }
}
