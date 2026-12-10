import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/chat_api.dart';
import '../data/models.dart';
import '../state/chat_store.dart';
import '../l10n/app_localizations.dart';

String failureText(AppLocalizations l, FailureKind? kind) => switch (kind) {
  FailureKind.credentials => l.invalidCredentials,
  FailureKind.network => l.networkError,
  FailureKind.server => l.serverError,
  FailureKind.unauthorized => l.sessionExpired,
  null => l.serverError,
};

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final userController = TextEditingController();
  final passwordController = TextEditingController();
  @override
  void dispose() {
    userController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final store = context.watch<ChatStore>();
    return Scaffold(
      appBar: AppBar(title: Text(l.appTitle)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.forum_rounded,
                    size: 72,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 24),
                  Semantics(
                    label: l.username,
                    child: TextField(
                      controller: userController,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l.username,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    label: l.password,
                    child: TextField(
                      controller: passwordController,
                      obscureText: true,
                      onSubmitted: (_) => store.login(
                        userController.text,
                        passwordController.text,
                      ),
                      decoration: InputDecoration(
                        labelText: l.password,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (store.sessionExpired)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        l.sessionExpired,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (store.loginError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        failureText(l, store.loginError),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: store.loginBusy
                        ? null
                        : () => store.login(
                            userController.text,
                            passwordController.text,
                          ),
                    icon: store.loginBusy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.login),
                    label: Text(l.login),
                  ),
                  const SizedBox(height: 16),
                  Text(l.loginHint, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ChatHome extends StatelessWidget {
  const ChatHome({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();
    final l = AppLocalizations.of(context)!;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final selected = store.selectedChannel;
    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && store.selectedChannel != null) store.selectChannel(null);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: !landscape && selected != null
              ? IconButton(
                  tooltip: l.back,
                  onPressed: () => store.selectChannel(null),
                  icon: const Icon(Icons.arrow_back),
                )
              : null,
          title: Text(
            !landscape && selected != null ? selected : l.channels,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: l.refresh,
              onPressed: () => selected != null
                  ? store.loadMessages(selected, refresh: true)
                  : store.loadChannels(),
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: l.logout,
              onPressed: () => store.logout(),
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: SafeArea(
          child: landscape
              ? Row(
                  children: [
                    SizedBox(width: 280, child: const ChannelList()),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: selected == null
                          ? Center(child: Text(l.chooseChannel))
                          : ChannelView(
                              key: ValueKey(selected),
                              channel: selected,
                            ),
                    ),
                  ],
                )
              : selected == null
              ? const ChannelList()
              : ChannelView(key: ValueKey(selected), channel: selected),
        ),
      ),
    );
  }
}

class ChannelList extends StatelessWidget {
  const ChannelList({super.key});
  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();
    final l = AppLocalizations.of(context)!;
    if (store.channelsLoading && store.channels.isEmpty) {
      return Center(
        child: CircularProgressIndicator(semanticsLabel: l.loading),
      );
    }
    if (store.channelsError != null && store.channels.isEmpty) {
      return ErrorPanel(
        text: failureText(l, store.channelsError),
        onRetry: store.loadChannels,
      );
    }
    return RefreshIndicator(
      onRefresh: store.loadChannels,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount:
            store.channels.length +
            (store.channelsError != null || store.channels.isEmpty ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= store.channels.length) {
            if (store.channelsError != null) {
              return ListTile(
                title: Text(l.channelsError),
                subtitle: Text(failureText(l, store.channelsError)),
                trailing: TextButton(
                  onPressed: store.loadChannels,
                  child: Text(l.retry),
                ),
              );
            }
            return ListTile(
              title: Text(l.emptyChannels),
              subtitle: Text(l.refreshHint),
            );
          }
          final channel = store.channels[index];
          return ListTile(
            selected: store.selectedChannel == channel,
            leading: const Icon(Icons.tag),
            title: Text(channel, maxLines: 2, overflow: TextOverflow.ellipsis),
            onTap: () => store.selectChannel(channel),
          );
        },
      ),
    );
  }
}

class ChannelView extends StatefulWidget {
  final String channel;
  const ChannelView({super.key, required this.channel});
  @override
  State<ChannelView> createState() => _ChannelViewState();
}

class _ChannelViewState extends State<ChannelView> {
  late final ScrollController scrollController;
  late final TextEditingController draftController;
  @override
  void initState() {
    super.initState();
    final store = context.read<ChatStore>();
    scrollController = ScrollController(
      initialScrollOffset: store.stateFor(widget.channel).scrollOffset,
    );
    scrollController.addListener(
      () => store.setScrollOffset(widget.channel, scrollController.offset),
    );
    draftController = TextEditingController(
      text: store.drafts[widget.channel] ?? '',
    );
    draftController.addListener(
      () => store.setDraft(widget.channel, draftController.text),
    );
  }

  @override
  void dispose() {
    scrollController.dispose();
    draftController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<ChatStore>();
    final state = store.stateFor(widget.channel);
    final l = AppLocalizations.of(context)!;
    final savedDraft = store.drafts[widget.channel] ?? '';
    if (draftController.text != savedDraft) {
      draftController.value = TextEditingValue(
        text: savedDraft,
        selection: TextSelection.collapsed(offset: savedDraft.length),
      );
    }
    final outgoing = state.outgoing;
    final sentIds = outgoing.map((m) => m.serverId).whereType<String>().toSet();
    final messages = state.messages
        .where((m) => !sentIds.contains(m.id))
        .toList();
    final count =
        outgoing.length +
        messages.length +
        (state.hasMore && state.loaded ? 1 : 0);
    return Column(
      children: [
        if (state.error != null && state.messages.isNotEmpty)
          MaterialBanner(
            content: Text(failureText(l, state.error)),
            actions: [
              TextButton(
                onPressed: () =>
                    store.loadMessages(widget.channel, refresh: true),
                child: Text(l.retry),
              ),
            ],
          ),
        Expanded(
          child: state.loading && !state.loaded
              ? Center(
                  child: CircularProgressIndicator(semanticsLabel: l.loading),
                )
              : state.error != null && !state.loaded
              ? ErrorPanel(
                  text: failureText(l, state.error),
                  onRetry: () => store.loadMessages(widget.channel),
                )
              : count == 0
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l.emptyMessages),
                      TextButton(
                        onPressed: () =>
                            store.loadMessages(widget.channel, refresh: true),
                        child: Text(l.refresh),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () =>
                      store.loadMessages(widget.channel, refresh: true),
                  child: ListView.builder(
                    controller: scrollController,
                    reverse: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(12),
                    itemCount: count,
                    itemBuilder: (context, index) {
                      if (index < outgoing.length) {
                        return OutgoingTile(
                          channel: widget.channel,
                          item: outgoing[index],
                        );
                      }
                      final messageIndex = index - outgoing.length;
                      if (messageIndex < messages.length) {
                        return MessageTile(message: messages[messageIndex]);
                      }
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: state.loadingOlder
                              ? const CircularProgressIndicator()
                              : Column(
                                  children: [
                                    if (state.olderError != null)
                                      Text(l.olderError),
                                    TextButton(
                                      onPressed: () =>
                                          store.loadOlder(widget.channel),
                                      child: Text(
                                        state.olderError == null
                                            ? l.loadOlder
                                            : l.retry,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      );
                    },
                  ),
                ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  label: l.message,
                  child: TextField(
                    controller: draftController,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: l.message,
                      labelText: l.message,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: l.send,
                onPressed: state.sending || savedDraft.trim().isEmpty
                    ? null
                    : () => store.send(widget.channel),
                icon: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class MessageTile extends StatelessWidget {
  final ChatMessage message;
  const MessageTile({super.key, required this.message});
  @override
  Widget build(BuildContext context) {
    final store = context.read<ChatStore>();
    final mine = message.from == store.username;
    final imagePath = message.imagePath;
    final api = store.api;
    final l = AppLocalizations.of(context)!;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Card(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.from,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 4),
                if (message.text != null) Text(message.text!),
                if (imagePath != null && imagePath.isNotEmpty)
                  Semantics(
                    button: true,
                    label: l.openImage,
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              ImageScreen(api: api, path: imagePath),
                        ),
                      ),
                      child: Image.network(
                        api.imageUri(imagePath, thumb: true).toString(),
                        width: 220,
                        height: 180,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            const Icon(Icons.broken_image, size: 80),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class OutgoingTile extends StatelessWidget {
  final String channel;
  final OutgoingMessage item;
  const OutgoingTile({super.key, required this.channel, required this.item});
  @override
  Widget build(BuildContext context) {
    final store = context.read<ChatStore>();
    final l = AppLocalizations.of(context)!;
    final status = switch (item.status) {
      DeliveryStatus.sending => l.sending,
      DeliveryStatus.sent => l.sent,
      DeliveryStatus.unconfirmed => l.unconfirmed,
    };
    return Align(
      alignment: Alignment.centerRight,
      child: Card(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.text),
                const SizedBox(height: 6),
                Text(status, style: Theme.of(context).textTheme.labelSmall),
                if (item.status == DeliveryStatus.unconfirmed)
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: Text(l.uncertainTitle),
                              content: Text(l.uncertainBody),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: Text(l.cancel),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: Text(l.retrySend),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await store.retrySend(channel, item.localId);
                          }
                        },
                        child: Text(l.retrySend),
                      ),
                      TextButton(
                        onPressed: () =>
                            store.restoreDraft(channel, item.localId),
                        child: Text(l.restoreDraft),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ImageScreen extends StatefulWidget {
  final ChatApi api;
  final String path;
  const ImageScreen({super.key, required this.api, required this.path});
  @override
  State<ImageScreen> createState() => _ImageScreenState();
}

class _ImageScreenState extends State<ImageScreen> {
  int attempt = 0;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final url = widget.api.imageUri(widget.path).toString();
    return Scaffold(
      appBar: AppBar(
        title: Text(l.appTitle),
        leading: IconButton(
          tooltip: l.close,
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5,
            child: Image.network(
              url,
              key: ValueKey(attempt),
              fit: BoxFit.contain,
              loadingBuilder: (context, child, progress) => progress == null
                  ? child
                  : Center(
                      child: CircularProgressIndicator(
                        value: progress.expectedTotalBytes == null
                            ? null
                            : progress.cumulativeBytesLoaded /
                                  progress.expectedTotalBytes!,
                      ),
                    ),
              errorBuilder: (context, error, stackTrace) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.imageError),
                  TextButton(
                    onPressed: () => setState(() => attempt++),
                    child: Text(l.retry),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ErrorPanel extends StatelessWidget {
  final String text;
  final VoidCallback onRetry;
  const ErrorPanel({super.key, required this.text, required this.onRetry});
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: Text(l.retry)),
        ],
      ),
    );
  }
}
