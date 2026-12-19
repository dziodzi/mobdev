import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/chat_message.dart';
import '../l10n/app_localizations.dart';
import '../state/models/outgoing_message.dart';
import '../state/session.dart';
import '../state/workspace.dart';
import 'chats_screen.dart' show newLocalId;
import 'cached_image.dart';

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
    // Открытый чат: пользователь смотрит конец ленты (загруженные/кэш
    // сообщения показаны сразу); новые сообщения дальше он не увидит, пока
    // не дойдёт до конца.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _workspace.setAtBottom(widget.chat, true);
    });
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
    // Пользователь в конце ленты? (reverse-список: 0 — самый низ, новые).
    final atBottom = position.pixels <= 80;
    _workspace.setAtBottom(widget.chat, atBottom);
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
    // Очищаем поле сразу: текст уже виден в переписке как «В очереди»
    // (или «Отправляется», если есть связь).
    _input.clear();
    _workspace.updateDraft(widget.chat, '');
    final localId = newLocalId();
    await _workspace.enqueueText(widget.chat, text, localId);
  }

  Future<void> _retry(OutgoingMessage item) async {
    final l10n = AppLocalizations.of(context);
    // Если сервер мог принять сообщение (ответ потерян или приложение
    // закрылось во время запроса) — предупреждаем о возможном дубле.
    if (item.retryNeedsWarning) {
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
    }
    await _workspace.retrySend(widget.chat, item.localId);
  }

  Future<void> _editQueued(OutgoingMessage item) async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) => _EditQueuedDialog(initialText: item.text),
    );
    if (text == null) return;
    _workspace.editQueued(widget.chat, item.localId, text);
  }

  void _returnToEditor(OutgoingMessage item) {
    _workspace.returnToEditor(widget.chat, item.localId);
    _inputFocus.requestFocus();
  }

  /// Перейти к концу ленты (кнопка «Новые сообщения»).
  void _jumpToNewest() {
    _workspace.setAtBottom(widget.chat, true);
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final workspace = ref.watch(workspaceProvider);
    final view = workspace.chats[widget.chat] ?? const ChatViewState();
    final muted = workspace.notifications[widget.chat]?.muted ?? false;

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
    final sending = view.outgoing.any((m) => m.isSending);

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
          tooltip: muted ? l10n.chatUnmute : l10n.chatMute,
          icon: Icon(
            muted
                ? Icons.notifications_off_outlined
                : Icons.notifications_active_outlined,
          ),
          onPressed: () => _workspace.toggleMuted(widget.chat),
        ),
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

    final isOfflineError = view.error?.kind == ApiErrorKind.network ||
        view.refreshError?.kind == ApiErrorKind.network;

    Widget body;
    if (!view.loaded &&
        view.messages.isEmpty &&
        view.outgoing.isEmpty &&
        view.loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (!view.loaded &&
        view.messages.isEmpty &&
        view.outgoing.isEmpty &&
        view.error != null) {
      if (view.error!.kind == ApiErrorKind.network) {
        // Канал ещё не загружался, а связи нет: показываем понятное
        // сообщение и даём повторить запрос.
        body = _CenteredMessage(
          icon: Icons.cloud_off,
          message: l10n.chatNotCached,
          hint: l10n.chatNotCachedHint,
          actionLabel: l10n.chatsRetry,
          onAction: () => unawaited(_workspace.loadFirstPage(widget.chat)),
        );
      } else {
        body = _CenteredMessage(
          icon: Icons.cloud_off,
          message: _errorText(l10n, view.error!),
          actionLabel: l10n.chatsRetry,
          onAction: () => unawaited(_workspace.loadFirstPage(widget.chat)),
        );
      }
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
      if (muted)
        _ChatBanner(
          message: l10n.chatMutedBanner,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          textColor: Theme.of(context).colorScheme.onSurfaceVariant,
          onRetry: () => _workspace.toggleMuted(widget.chat),
          retryLabel: l10n.chatUnmute,
        ),
      if (workspace.offline && view.messages.isNotEmpty)
        _ChatBanner(
          message: l10n.chatOfflineCached,
          color: Theme.of(context).colorScheme.tertiaryContainer,
          textColor: Theme.of(context).colorScheme.onTertiaryContainer,
          onRetry: () => unawaited(_workspace.refreshChat(widget.chat)),
          retryLabel: l10n.chatsRetry,
        ),
      if (workspace.connectionLost && !workspace.offline)
        _ChatBanner(
          message: l10n.connectionLost,
          color: Theme.of(context).colorScheme.tertiaryContainer,
          textColor: Theme.of(context).colorScheme.onTertiaryContainer,
          onRetry: () => unawaited(_workspace.refreshChat(widget.chat)),
          retryLabel: l10n.chatsRetry,
        ),
      if (view.refreshError != null &&
          !isOfflineError &&
          (view.loaded || view.messages.isNotEmpty))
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
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: body),
              // Кнопка «Новые сообщения», если пользователь читает
              // историю выше, а в канал пришли новые сообщения.
              if (view.bufferedNew > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12,
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: '${l10n.chatNewMessages}: ${view.bufferedNew}',
                      child: FilledButton.tonalIcon(
                        onPressed: _jumpToNewest,
                        icon: const Icon(Icons.arrow_downward),
                        label: Text('${l10n.chatNewMessages} (${view.bufferedNew})'),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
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
    // Отправленные локальные элементы (kind == sent) в ленте не
    // показываются: подтверждённое сообщение уже есть в истории с серверным
    // id (и дубликаты объединяются по id в mergeMessages).
    final serverMessages = view.messages;

    // Список перевёрнут (reverse: true): index 0 — нижний элемент.
    // Порядок: новые исходящие снизу → новые серверные → старые → футер.
    final pendingOutgoing =
        view.outgoing.where((o) => !o.isSent).toList(growable: false);
    final items = <_ListItem>[
      for (final o in pendingOutgoing.reversed) _OutgoingItem(o),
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
              toEditorLabel: l10n.messageToEditor,
              editLabel: l10n.messageEdit,
              cancelLabel: l10n.messageCancel,
              removeLabel: l10n.messageRemoveFromQueue,
              onRetry: () => _retry(outgoing),
              onReturnToEditor: () => _returnToEditor(outgoing),
              onEdit: () => _editQueued(outgoing),
              onCancel: () => _workspace.cancelQueued(widget.chat, outgoing.localId),
              onRemove: () =>
                  _workspace.removeFromQueue(widget.chat, outgoing.localId),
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

/// Локальное исходящее сообщение с видимым статусом и действиями очереди.
class _OutgoingMessageView extends StatelessWidget {
  const _OutgoingMessageView({
    super.key,
    required this.item,
    required this.retryLabel,
    required this.toEditorLabel,
    required this.editLabel,
    required this.cancelLabel,
    required this.removeLabel,
    required this.onRetry,
    required this.onReturnToEditor,
    required this.onEdit,
    required this.onCancel,
    required this.onRemove,
  });

  final OutgoingMessage item;
  final String retryLabel;
  final String toEditorLabel;
  final String editLabel;
  final String cancelLabel;
  final String removeLabel;
  final VoidCallback onRetry;
  final VoidCallback onReturnToEditor;
  final VoidCallback onEdit;
  final VoidCallback onCancel;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final isSending = item.isSending;
    final isQueued = item.isQueued;
    final isError = item.isIndeterminate || item.isFailed;
    final isIndeterminate = item.isIndeterminate;

    final status = switch (item.kind) {
      OutgoingKind.queued => l10n.messageStatusQueued,
      OutgoingKind.sending => l10n.messageStatusSending,
      OutgoingKind.sent => l10n.messageStatusSent,
      OutgoingKind.indeterminate => l10n.messageStatusFailed,
      OutgoingKind.failed => l10n.messageStatusFailedSafe,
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
              color: isIndeterminate
                  ? scheme.errorContainer
                  : scheme.primaryContainer.withValues(
                      alpha: isSending || isQueued ? 0.6 : 1,
                    ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              item.text,
              style: TextStyle(
                color: isIndeterminate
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
              else if (isQueued)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.schedule,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else if (isError)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(Icons.error_outline, size: 14, color: scheme.error),
                ),
              Flexible(
                child: Text(
                  status,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: isIndeterminate || item.isFailed
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                    fontWeight: isIndeterminate || item.isFailed
                        ? FontWeight.w600
                        : null,
                  ),
                ),
              ),
            ],
          ),
          // Пока отправка не началась, сообщение можно изменить или отменить.
          if (item.canEdit)
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.end,
              children: [
                TextButton(onPressed: onEdit, child: Text(editLabel)),
                TextButton(onPressed: onCancel, child: Text(cancelLabel)),
              ],
            ),
          if (isError)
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
                  onPressed: onRemove,
                  child: Text(removeLabel),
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
                ? CachedThumbImage(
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

/// Диалог изменения сообщения в очереди.
///
/// Контроллер создаётся и освобождается самим диалогом: его нельзя освобождать
/// сразу после `showDialog`, пока идёт анимация закрытия.
class _EditQueuedDialog extends StatefulWidget {
  const _EditQueuedDialog({required this.initialText});

  final String initialText;

  @override
  State<_EditQueuedDialog> createState() => _EditQueuedDialogState();
}

class _EditQueuedDialogState extends State<_EditQueuedDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialText);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final value = _controller.text;
    if (value.trim().isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.messageEditTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: 5,
        decoration: const InputDecoration(border: OutlineInputBorder()),
        onSubmitted: (_) => _confirm(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.messageEditCancel),
        ),
        FilledButton(
          onPressed: _confirm,
          child: Text(l10n.messageEditConfirm),
        ),
      ],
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
                onPressed: canSend ? onSend : null,
                icon: const Icon(Icons.send),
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
    this.hint,
  });

  final IconData icon;
  final String message;
  final String? hint;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (hint != null) ...[
              const SizedBox(height: 8),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}
