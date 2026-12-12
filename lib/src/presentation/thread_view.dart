import 'dart:io';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../data/chat_api.dart';
import '../data/media_cache.dart';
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
    _thread?.scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void dispose() {
    _thread?.scroll.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    final thread = _thread;
    if (thread == null || !thread.scroll.hasClients) return;
    final atBottom = thread.scroll.position.pixels <= 64;
    if (thread.atBottom != atBottom) {
      widget.chats.setAtBottom(widget.channel, atBottom);
    }
    _loadIfAtTop();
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
    final notCached =
        !thread.hasCache &&
        !thread.loaded &&
        !thread.loading &&
        messages.isEmpty &&
        thread.loadError != null;
    return Column(
      children: [
        if (thread.loadError != null)
          MaterialBanner(
            content: Text(
              messages.isNotEmpty
                  ? '${l10n.showingCached}. ${chatErrorText(l10n, thread.loadError!)}'
                  : chatErrorText(l10n, thread.loadError!),
            ),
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
          child: Stack(
            children: [
              messages.isEmpty && thread.loading
                  ? const Center(child: CircularProgressIndicator())
                  : notCached
                  ? Center(child: Text(l10n.chatNotCached))
                  : messages.isEmpty && thread.loadError != null
                  ? Center(child: Text(l10n.chatNotCached))
                  : messages.isEmpty
                  ? Center(child: Text(l10n.emptyMessages))
                  : RefreshIndicator(
                      onRefresh: () =>
                          widget.chats.loadLatest(widget.channel),
                      child: ListView.builder(
                        controller: thread.scroll,
                        reverse: true,
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount:
                            messages.length + (thread.loadingOlder ? 1 : 0),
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
                            user: widget.chats.user,
                            media: widget.chats.media,
                            onOpenImage: message.imageLink == null
                                ? null
                                : () => _openImage(context, message.imageLink!),
                            onOutgoing:
                                message.outgoing == OutgoingStatus.queued ||
                                    message.outgoing ==
                                        OutgoingStatus.unconfirmed
                                ? () => _resolveOutgoing(context, message)
                                : null,
                          );
                        },
                      ),
                    ),
              if (thread.showJumpToLatest)
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: FilledButton.tonal(
                    onPressed: () => widget.chats.jumpToLatest(widget.channel),
                    child: Text(l10n.newMessages),
                  ),
                ),
            ],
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

  Future<void> _openImage(BuildContext context, String link) async {
    final media = widget.chats.media;
    final user = widget.chats.user;
    final cached = await media.imageFile(user, link);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ImagePage(
          url: chatMediaUrl('img', link),
          cachedFile: cached,
          onDownload: () async {
            await media.ensureImage(user, link);
            return media.imageFile(user, link);
          },
        ),
      ),
    );
  }

  Future<void> _resolveOutgoing(
    BuildContext context,
    ChatMessage message,
  ) async {
    final l10n = AppLocalizations.of(context);
    final queued = message.outgoing == OutgoingStatus.queued;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(queued ? l10n.editQueued : l10n.retrySendTitle),
        content: Text(
          queued ? message.text ?? '' : l10n.retrySendWarning,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'remove'),
            child: Text(queued ? l10n.cancelQueued : l10n.removeUnconfirmed),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'edit'),
            child: Text(queued ? l10n.editQueued : l10n.returnToEditor),
          ),
          if (!queued)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'retry'),
              child: Text(l10n.retrySend),
            ),
        ],
      ),
    );
    if (!mounted || action == null || action == 'cancel') return;
    if (action == 'remove') {
      widget.chats.cancelQueued(widget.channel, message.id);
      return;
    }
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
    required this.user,
    required this.media,
    required this.onOpenImage,
    required this.onOutgoing,
  });

  final ChatMessage message;
  final String user;
  final MediaCache media;
  final VoidCallback? onOpenImage;
  final VoidCallback? onOutgoing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final status = switch (message.outgoing) {
      null => null,
      OutgoingStatus.queued => l10n.queued,
      OutgoingStatus.sending => l10n.sending,
      OutgoingStatus.sent => l10n.sent,
      OutgoingStatus.unconfirmed => l10n.unconfirmed,
    };
    final caption = status == null ? message.from : '${message.from} · $status';
    return ListTile(
      onTap: onOutgoing,
      title: message.imageLink != null
          ? Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                button: true,
                label: l10n.openImage,
                child: InkWell(
                  onTap: onOpenImage,
                  child: FutureBuilder<File?>(
                    future: media.thumbFile(user, message.imageLink!),
                    builder: (context, snapshot) {
                      final file = snapshot.data;
                      if (file != null) {
                        return Image.file(file, height: 160);
                      }
                      return Image.network(
                        chatMediaUrl('thumb', message.imageLink!),
                        height: 160,
                        errorBuilder: (_, _, _) => Text(l10n.imageLoadFailed),
                      );
                    },
                  ),
                ),
              ),
            )
          : Text(message.text ?? ''),
      subtitle: Text(caption),
    );
  }
}
