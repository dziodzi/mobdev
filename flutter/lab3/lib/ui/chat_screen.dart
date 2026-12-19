import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/chat_message.dart';
import '../l10n/app_localizations.dart';
import '../state/models/outgoing_message.dart';
import '../state/session.dart';
import '../state/workspace.dart';
import 'chats_screen.dart' show newLocalId;

/// Экран просмотра одного канала.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.chat, required this.isWide});

  final String chat;

  /// Ландшафт/планшет: чат открыт в правой панели, слева список.
  final bool isWide;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  late final TextEditingController _input;
  late final ScrollController _scroll;
  final FocusNode _inputFocus = FocusNode();
  double _lastOffset = 0;
  double _lastMaxExtent = 0;

  WorkspaceNotifier get _workspace => ref.read(workspaceProvider.notifier);

  @override
  void initState() {
    super.initState();
    final drafts = ref.read(workspaceProvider).drafts;
    _input = TextEditingController(text: drafts[widget.chat] ?? '');
    final savedOffset = _workspace.scrollOffsetOf(widget.chat) ?? 0;
    _scroll = ScrollController(initialScrollOffset: savedOffset);
    _scroll.addListener(_onScroll);
    _input.addListener(_onInputChanged);
    _inputFocus.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _input.removeListener(_onInputChanged);
    _inputFocus.removeListener(_onFocusChanged);
    _inputFocus.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _input.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    _workspace.updateDraft(widget.chat, _input.text);
    if (mounted) setState(() {});
  }

  bool _sentTyping = false;

  void _onFocusChanged() {
    if (_inputFocus.hasFocus) {
      if (!_sentTyping) {
        _sentTyping = true;
        ref.read(activeSocketProvider)?.sendTyping(widget.chat);
      }
    } else if (_sentTyping) {
      _sentTyping = false;
      ref.read(activeSocketProvider)?.sendEndTyping();
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    _lastOffset = position.pixels;
    _lastMaxExtent = position.maxScrollExtent;
    _workspace.setScrollOffset(widget.chat, position.pixels);
    // Прокрутка к началу истории — подгружаем предыдущие сообщения.
    final view = ref.read(workspaceProvider).chats[widget.chat];
    if (view == null) return;
    if (position.pixels >= position.maxScrollExtent - 300 &&
        view.hasMore &&
        !view.loadingOlder &&
        !view.loading &&
        view.messages.isNotEmpty) {
      unawaited(_workspace.loadOlder(widget.chat));
    }
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty) return;
    // Очищаем поле сразу: текст уже виден в списке как «Отправляется».
    _input.clear();
    _workspace.updateDraft(widget.chat, '');
    final localId = newLocalId();
    // sendText сам защищён от двойного нажатия по localId, а кнопка
    // блокируется, пока идёт отправка (см. build).
    await _workspace.sendText(widget.chat, text, localId);
  }

  Future<void> _retry(OutgoingMessage item) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.messageRetryConfirmTitle),
        content: Text(l10n.messageRetryConfirmText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.messageRetryConfirmNo),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.messageRetryConfirmYes),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _workspace.retrySend(widget.chat, item.localId);
  }

  void _returnToEditor(OutgoingMessage item) {
    _workspace.returnToEditor(widget.chat, item.localId);
    _inputFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final workspace = ref.watch(workspaceProvider);
    final view = workspace.chats[widget.chat] ?? const ChatViewState();

    // После «Вернуть в редактор» (или смены черновика извне) синхронизируем поле.
    ref.listen<Map<String, String>>(
      workspaceProvider.select((s) => s.drafts),
      (previous, next) {
        final draft = next[widget.chat] ?? '';
        if (draft != _input.text) {
          _input.value = TextEditingValue(
            text: draft,
            selection: TextSelection.collapsed(offset: draft.length),
          );
        }
      },
    );

    // При появлении новых сообщений внизу и прокрутке не в самом низу —
    // сохраняем видимое место (в reverse-списке вставка внизу сдвигает всё).
    ref.listen<int>(
      workspaceProvider.select((s) => s.chats[widget.chat]?.messages.length ?? 0),
      (previous, next) {
        if (!mounted || previous == null || next <= previous) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scroll.hasClients) return;
          final position = _scroll.position;
          final delta = position.maxScrollExtent - _lastMaxExtent;
          if (delta > 0 && _lastOffset > 80) {
            final target = (_lastOffset + delta).clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            );
            position.jumpTo(target);
          }
        });
      },
    );

    final hasDraft = _input.text.trim().isNotEmpty;
    final sending = view.outgoing.any((m) => m.kind == OutgoingKind.sending);

    final appBar = AppBar(
      leading: widget.isWide
          ? null
          : IconButton(
              tooltip: l10n.chatBack,
              icon: const Icon(Icons.arrow_back),
              onPressed: () => _workspace.closeChat(),
            ),
      title: Text(widget.chat, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [
        IconButton(
          tooltip: l10n.chatRefresh,
          icon: view.refreshing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh),
          onPressed: view.refreshing
              ? null
              : () => unawaited(_workspace.refreshChat(widget.chat)),
        ),
      ],
    );

    Widget body;
    if (!view.loaded && view.loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (!view.loaded && view.error != null && view.messages.isEmpty && view.outgoing.isEmpty) {
      body = _CenteredMessage(
        icon: Icons.cloud_off,
        message: _errorText(l10n, view.error!),
        actionLabel: l10n.chatsRetry,
        onAction: () => unawaited(_workspace.loadFirstPage(widget.chat)),
      );
    } else if (view.messages.isEmpty && view.outgoing.isEmpty && view.loaded) {
      body = RefreshIndicator(
        onRefresh: () => _workspace.refreshChat(widget.chat),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.4,
              child: Center(child: Text(l10n.chatEmpty)),
            ),
          ],
        ),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: () => _workspace.refreshChat(widget.chat),
        child: _buildMessageList(l10n, view),
      );
    }

    final banners = <Widget>[
      if (workspace.connectionLost)
        _ChatBanner(
          message: l10n.connectionLost,
          color: Theme.of(context).colorScheme.tertiaryContainer,
          textColor: Theme.of(context).colorScheme.onTertiaryContainer,
          onRetry: () => unawaited(_workspace.refreshChat(widget.chat)),
          retryLabel: l10n.chatsRetry,
        ),
      if (view.refreshError != null && (view.loaded || view.messages.isNotEmpty))
        _ChatBanner(
          message: _refreshErrorText(l10n, view.refreshError!),
          color: Theme.of(context).colorScheme.errorContainer,
          textColor: Theme.of(context).colorScheme.onErrorContainer,
          onRetry: () => unawaited(_workspace.refreshChat(widget.chat)),
          retryLabel: l10n.chatsRetry,
        ),
    ];

    return Column(
      children: [
        appBar,
        ...banners,
        Expanded(child: body),
        _Composer(
          controller: _input,
          focusNode: _inputFocus,
          hint: l10n.chatMessageHint,
          sendTooltip: l10n.chatSend,
          canSend: hasDraft,
          sending: sending,
          onSend: _send,
        ),
      ],
    );
  }

  Widget _buildMessageList(AppLocalizations l10n, ChatViewState view) {
    // Подтверждённые сервером сообщения, которые уже есть и среди
    // отправленных локально (kind == sent), не показываем дважды.
    final confirmedSentIds = {
      for (final o in view.outgoing)
        if (o.kind == OutgoingKind.sent && o.serverId != null) o.serverId!,
    };
    final serverMessages = view.messages
        .where((m) => !confirmedSentIds.contains(m.id))
        .toList(growable: false);

    // Список перевёрнут (reverse: true): index 0 — нижний элемент.
    // Порядок: новые исходящие снизу → новые серверные → старые → футер.
    final items = <_ListItem>[
      for (final o in view.outgoing.reversed) _OutgoingItem(o),
      for (final m in serverMessages.reversed) _ServerItem(m),
    ];

    // Футер в конце перевёрнутого списка — это верх (начало истории).
    final _FooterItem footer;
    if (view.loadingOlder) {
      footer = _FooterItem(type: _FooterType.loading);
    } else if (view.olderError != null) {
      footer = _FooterItem(type: _FooterType.error, error: view.olderError);
    } else if (view.hasMore && view.messages.isNotEmpty) {
      footer = _FooterItem(type: _FooterType.loadMore);
    } else if (view.messages.isNotEmpty) {
      footer = _FooterItem(type: _FooterType.beginning);
    } else {
      footer = _FooterItem(type: _FooterType.none);
    }
    if (footer.type != _FooterType.none) items.add(footer);

    return ListView.builder(
      controller: _scroll,
      reverse: true,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        switch (item) {
          case _ServerItem(:final message):
            return _MessageView(
              key: ValueKey(message.key),
              message: message,
              onImageTap: () => _workspace.openImage(message.imageLink!),
            );
          case _OutgoingItem(:final outgoing):
            return _OutgoingMessageView(
              key: ValueKey('local:${outgoing.localId}'),
              item: outgoing,
              retryLabel: l10n.messageRetry,
              retryConfirmTitle: l10n.messageRetryConfirmTitle,
              retryConfirmText: l10n.messageRetryConfirmText,
              retryConfirmYes: l10n.messageRetryConfirmYes,
              retryConfirmNo: l10n.messageRetryConfirmNo,
              toEditorLabel: l10n.messageToEditor,
              onRetry: () => _retry(outgoing),
              onReturnToEditor: () => _returnToEditor(outgoing),
            );
          case _FooterItem(:final type, :final error):
            return _HistoryFooter(
              type: type,
              error: error,
              onLoadMore: () => unawaited(_workspace.loadOlder(widget.chat)),
              l10n: l10n,
              errorText: error == null ? '' : _olderErrorText(l10n, error),
            );
        }
      },
    );
  }

  String _errorText(AppLocalizations l10n, ApiException e) {
    return switch (e.kind) {
      ApiErrorKind.unauthorized => l10n.chatErrorAuth,
      ApiErrorKind.network || ApiErrorKind.indeterminate => l10n.chatErrorNetwork,
      ApiErrorKind.server || ApiErrorKind.request => l10n.chatErrorServer,
    };
  }

  String _refreshErrorText(AppLocalizations l10n, ApiException e) {
    return switch (e.kind) {
      ApiErrorKind.unauthorized => l10n.chatErrorAuth,
      ApiErrorKind.network || ApiErrorKind.indeterminate => l10n.refreshErrorKeptOld,
      ApiErrorKind.server || ApiErrorKind.request => l10n.refreshErrorKeptOldServer,
    };
  }

  String _olderErrorText(AppLocalizations l10n, ApiException e) {
    return switch (e.kind) {
      ApiErrorKind.unauthorized => l10n.chatOlderErrorAuth,
      ApiErrorKind.network || ApiErrorKind.indeterminate => l10n.chatOlderErrorNetwork,
      ApiErrorKind.server || ApiErrorKind.request => l10n.chatOlderErrorServer,
    };
  }
}

sealed class _ListItem {
  const _ListItem();
}

class _ServerItem extends _ListItem {
  const _ServerItem(this.message);
  final ChatMessage message;
}

class _OutgoingItem extends _ListItem {
  const _OutgoingItem(this.outgoing);
  final OutgoingMessage outgoing;
}

enum _FooterType { none, loadMore, loading, error, beginning }

class _FooterItem extends _ListItem {
  const _FooterItem({required this.type, this.error});
  final _FooterType type;
  final ApiException? error;
}

/// Футер начала истории (верх списка).
class _HistoryFooter extends StatelessWidget {
  const _HistoryFooter({
    required this.type,
    required this.onLoadMore,
    required this.l10n,
    required this.errorText,
    this.error,
  });

  final _FooterType type;
  final VoidCallback onLoadMore;
  final AppLocalizations l10n;
  final String errorText;
  final ApiException? error;

  @override
  Widget build(BuildContext context) {
    switch (type) {
      case _FooterType.none:
        return const SizedBox.shrink();
      case _FooterType.loading:
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(l10n.chatLoadingOlder),
            ],
          ),
        );
      case _FooterType.error:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      errorText,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  TextButton(onPressed: onLoadMore, child: Text(l10n.chatsRetry)),
                ],
              ),
            ),
          ),
        );
      case _FooterType.loadMore:
        return Padding(
          padding: const EdgeInsets.all(8),
          child: Center(
            child: TextButton(
              onPressed: onLoadMore,
              child: Text(l10n.chatLoadOlder),
            ),
          ),
        );
      case _FooterType.beginning:
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Center(
            child: Text(
              l10n.chatBeginning,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ),
        );
    }
  }
}

/// Локальное исходящее сообщение с видимым статусом.
class _OutgoingMessageView extends StatelessWidget {
  const _OutgoingMessageView({
    super.key,
    required this.item,
    required this.retryLabel,
    required this.retryConfirmTitle,
    required this.retryConfirmText,
    required this.retryConfirmYes,
    required this.retryConfirmNo,
    required this.toEditorLabel,
    required this.onRetry,
    required this.onReturnToEditor,
  });

  final OutgoingMessage item;
  final String retryLabel;
  final String retryConfirmTitle;
  final String retryConfirmText;
  final String retryConfirmYes;
  final String retryConfirmNo;
  final String toEditorLabel;
  final VoidCallback onRetry;
  final VoidCallback onReturnToEditor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final isSending = item.kind == OutgoingKind.sending;
    final isSent = item.kind == OutgoingKind.sent;
    final isFailed = item.kind == OutgoingKind.failed;

    final status = switch (item.kind) {
      OutgoingKind.sending => l10n.messageStatusSending,
      OutgoingKind.sent => l10n.messageStatusSent,
      OutgoingKind.failed => l10n.messageStatusFailed,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.8,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isFailed
                  ? scheme.errorContainer
                  : scheme.primaryContainer.withValues(
                      alpha: isSending ? 0.6 : 1,
                    ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              item.text,
              style: TextStyle(
                color: isFailed
                    ? scheme.onErrorContainer
                    : scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSending)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  ),
                )
              else if (isSent)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(Icons.check, size: 14, color: scheme.primary),
                ),
              Text(
                status,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: isFailed ? scheme.error : scheme.onSurfaceVariant,
                  fontWeight: isFailed ? FontWeight.w600 : null,
                ),
              ),
            ],
          ),
          if (isFailed)
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.replay, size: 18),
                  label: Text(retryLabel),
                ),
                TextButton(
                  onPressed: onReturnToEditor,
                  child: Text(toEditorLabel),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Подтверждённое сообщение с сервера.
class _MessageView extends StatelessWidget {
  const _MessageView({super.key, required this.message, required this.onImageTap});

  final ChatMessage message;
  final VoidCallback onImageTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final maxWidth = MediaQuery.sizeOf(context).width * 0.8;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message.from,
            style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary),
          ),
          const SizedBox(height: 2),
          Container(
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: message.isImage
                ? _ThumbImage(
                    link: message.imageLink!,
                    onTap: onImageTap,
                    errorText: l10n.messageImageLoadError,
                    retryLabel: l10n.messageImageRetry,
                    openLabel: l10n.messageImageOpen,
                  )
                : SelectableText(message.text ?? ''),
          ),
          const SizedBox(height: 2),
          Text(
            _formatTime(message.time),
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

String _formatTime(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}.${two(local.month)}.${local.year} '
      '${two(local.hour)}:${two(local.minute)}';
}

/// Миниатюра изображения из /thumb/ с состояниями загрузки и ошибки.
class _ThumbImage extends ConsumerStatefulWidget {
  const _ThumbImage({
    required this.link,
    required this.onTap,
    required this.errorText,
    required this.retryLabel,
    required this.openLabel,
  });

  final String link;
  final VoidCallback onTap;
  final String errorText;
  final String retryLabel;
  final String openLabel;

  @override
  ConsumerState<_ThumbImage> createState() => _ThumbImageState();
}

class _ThumbImageState extends ConsumerState<_ThumbImage> {
  int _attempt = 0;

  @override
  Widget build(BuildContext context) {
    final api = ref.read(chatApiProvider);
    final url = api.thumbUrl(widget.link);
    return Semantics(
      button: true,
      label: widget.openLabel,
      child: GestureDetector(
        onTap: widget.onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240, maxHeight: 240),
            child: Image.network(
              url,
              key: ValueKey('$url#$_attempt'),
              fit: BoxFit.cover,
              semanticLabel: widget.openLabel,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const SizedBox(
                  width: 160,
                  height: 120,
                  child: Center(child: CircularProgressIndicator()),
                );
              },
              errorBuilder: (context, error, stack) {
                return Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.broken_image_outlined),
                      const SizedBox(height: 4),
                      Text(widget.errorText, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: () => setState(() => _attempt++),
                        child: Text(widget.retryLabel),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Поле ввода и кнопка отправки.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.sendTooltip,
    required this.canSend,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final String sendTooltip;
  final bool canSend;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 2,
      color: scheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: hint,
                    border: const OutlineInputBorder(),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: sendTooltip,
                onPressed: (canSend && !sending) ? onSend : null,
                icon: sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatBanner extends StatelessWidget {
  const _ChatBanner({
    required this.message,
    required this.color,
    required this.textColor,
    required this.onRetry,
    required this.retryLabel,
  });

  final String message;
  final Color color;
  final Color textColor;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(message, style: TextStyle(color: textColor)),
            ),
            TextButton(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}
