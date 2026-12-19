import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models/api_error.dart';
import '../l10n/app_localizations.dart';
import '../state/session.dart';
import '../state/workspace.dart';

/// Список каналов из /channels.
///
/// Состояния: загрузка, пустой список, ошибка с кнопкой «Повторить».
/// Обновление пользователем — pull-to-refresh и кнопка в AppBar.
class ChatsList extends ConsumerStatefulWidget {
  const ChatsList({super.key, required this.selectedChat});

  final String? selectedChat;

  @override
  ConsumerState<ChatsList> createState() => _ChatsListState();
}

class _ChatsListState extends ConsumerState<ChatsList> {
  Future<void> _refresh() async {
    await ref.read(workspaceProvider.notifier).loadChannels(force: true);
  }

  Future<void> _createChat() async {
    final l10n = AppLocalizations.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _CreateChatDialog(l10n: l10n),
    );
    if (name == null || !mounted) return;
    final error = await ref
        .read(workspaceProvider.notifier)
        .createChannel(name);
    if (!mounted || error == null) return;
    final message = switch (error.kind) {
      ApiErrorKind.unauthorized => l10n.chatsErrorAuth,
      ApiErrorKind.network || ApiErrorKind.indeterminate => l10n.chatCreateNetwork,
      ApiErrorKind.server => l10n.chatCreateServer,
      ApiErrorKind.request =>
        error.message == 'exists' ? l10n.chatCreateExists : l10n.chatCreateInvalid,
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmLogout() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.logoutConfirmTitle),
        content: Text(l10n.logoutConfirmText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.logoutConfirmNo),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.logoutConfirmYes),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    // Выход сам сохранит/очистит всё локальное.
    await ref.read(sessionControllerProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final workspace = ref.watch(workspaceProvider);
    final notifier = ref.read(workspaceProvider.notifier);
    final session = ref.watch(sessionControllerProvider);
    final username = session is SessionAuthorized ? session.username : '';

    final showInitialLoading =
        workspace.channels.isEmpty &&
        !workspace.channelsLoaded &&
        workspace.channelsLoading;
    final showInitialError =
        workspace.channels.isEmpty &&
        !workspace.channelsLoaded &&
        workspace.channelsError != null;

    Widget body;
    if (showInitialLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (showInitialError) {
      body = _ErrorState(
        message: _channelsErrorText(l10n, workspace.channelsError!),
        retryLabel: l10n.chatsRetry,
        onRetry: () => notifier.loadChannels(force: true),
      );
    } else if (workspace.channels.isEmpty) {
      body = RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.5,
              child: Center(child: Text(l10n.chatsEmpty)),
            ),
          ],
        ),
      );
    } else {
      final errorShown = workspace.channelsError != null;
      body = RefreshIndicator(
        onRefresh: _refresh,
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: workspace.channels.length + (errorShown ? 1 : 0),
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            if (errorShown && index == 0) {
              return _InlineError(
                message: workspace.offline
                    ? l10n.refreshErrorKeptOld
                    : _channelsErrorText(l10n, workspace.channelsError!),
                retryLabel: l10n.chatsRetry,
                onRetry: () => notifier.loadChannels(force: true),
              );
            }
            final chat = workspace.channels[index - (errorShown ? 1 : 0)];
            final selected = chat == widget.selectedChat;
            final draft = workspace.drafts[chat];
            final hasDraft = draft != null && draft.trim().isNotEmpty;
            final unread = workspace.notifications[chat]?.unread ?? 0;
            final muted = workspace.notifications[chat]?.muted ?? false;
            return ListTile(
              selected: selected,
              leading: Badge(
                isLabelVisible: unread > 0,
                label: Semantics(
                  label: l10n.unreadBadgeSemantics(unread),
                  excludeSemantics: true,
                  child: Text('$unread'),
                ),
                child: CircleAvatar(child: Text(_initial(chat))),
              ),
              title: Text(chat, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: hasDraft
                  ? Text(
                      draft,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontStyle: FontStyle.italic),
                    )
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: muted ? l10n.chatUnmute : l10n.chatMute,
                    icon: Icon(
                      muted
                          ? Icons.notifications_off_outlined
                          : Icons.notifications_active_outlined,
                    ),
                    onPressed: () => notifier.toggleMuted(chat),
                  ),
                  if (hasDraft) const Icon(Icons.edit_note),
                ],
              ),
              onTap: () => notifier.openChat(chat),
            );
          },
        ),
      );
    }

    return Column(
      children: [
        AppBar(
          title: Text(
            username.isEmpty ? l10n.chatsTitle : '${l10n.chatsTitle} · $username',
          ),
          actions: [
            IconButton(
              tooltip: l10n.chatCreate,
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: _createChat,
            ),
            IconButton(
              tooltip: l10n.chatsRefresh,
              icon: const Icon(Icons.refresh),
              onPressed: workspace.channelsLoading ? null : _refresh,
            ),
            IconButton(
              tooltip: l10n.logout,
              icon: const Icon(Icons.logout),
              onPressed: _confirmLogout,
            ),
          ],
        ),
        // Отказ в разрешении на уведомления не мешает чату: счётчики
        // непрочитанного и тихий режим продолжают работать. Пользователю
        // достаточно один раз объяснить, почему уведомлений нет.
        if (!workspace.notificationsAllowed)
          _NotificationsDisabledBanner(text: l10n.notificationsDisabled),
        Expanded(child: body),
      ],
    );
  }

  String _initial(String chat) {
    final trimmed = chat.trim();
    return trimmed.isEmpty ? '#' : trimmed[0].toUpperCase();
  }

  String _channelsErrorText(AppLocalizations l10n, ApiException e) {
    return switch (e.kind) {
      ApiErrorKind.unauthorized => l10n.chatsErrorAuth,
      ApiErrorKind.network || ApiErrorKind.indeterminate =>
        l10n.chatsErrorNetwork,
      ApiErrorKind.server || ApiErrorKind.request => l10n.chatsErrorServer,
    };
  }
}

/// Подсказка, что уведомления на устройстве запрещены.
///
/// Показывается один раз за сессию и не мешает работе: счётчики непрочитанного
/// и тихий режим продолжают работать.
class _NotificationsDisabledBanner extends StatelessWidget {
  const _NotificationsDisabledBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(
              Icons.notifications_off_outlined,
              size: 20,
              color: scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(child: Text(message)),
            TextButton(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}

/// Диалог ввода названия нового канала.
///
/// Проверяет имя до запроса; возвращает введённое имя (как есть) или null.
class _CreateChatDialog extends StatefulWidget {
  const _CreateChatDialog({required this.l10n});

  final AppLocalizations l10n;

  @override
  State<_CreateChatDialog> createState() => _CreateChatDialogState();
}

class _CreateChatDialogState extends State<_CreateChatDialog> {
  final _controller = TextEditingController();
  String? _validation;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text;
    if (WorkspaceNotifier.normalizeChannelName(text) == null) {
      setState(() => _validation = widget.l10n.chatCreateInvalid);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(l10n.chatCreateTitle),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        onChanged: (_) {
          if (_validation != null) setState(() => _validation = null);
        },
        decoration: InputDecoration(
          labelText: l10n.chatCreateHint,
          helperText: l10n.chatCreateHelper,
          errorText: _validation,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.chatCreateCancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(l10n.chatCreateConfirm),
        ),
      ],
    );
  }
}
