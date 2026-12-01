import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import 'chat_error_text.dart';
import 'chats_controller.dart';
import 'session_controller.dart';
import 'thread_view.dart';

class ChannelsPage extends StatelessWidget {
  const ChannelsPage({super.key, required this.session, required this.chats});

  final SessionController session;
  final ChatsController chats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    return ListenableBuilder(
      listenable: chats,
      builder: (context, _) {
        final selected = chats.selected;
        final list = _ChannelList(chats: chats);
        return PopScope(
          canPop: selected == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) chats.select(null);
          },
          child: Scaffold(
            appBar: AppBar(
              leading: !landscape && selected != null
                  ? IconButton(
                      tooltip: l10n.backToChats,
                      onPressed: () => chats.select(null),
                      icon: const Icon(Icons.arrow_back),
                    )
                  : null,
              title: Text(selected ?? l10n.channelsTitle),
              actions: [
                IconButton(
                  tooltip: l10n.refresh,
                  onPressed: () {
                    final channel = chats.selected;
                    if (channel != null) chats.loadLatest(channel);
                    chats.refreshChannels();
                  },
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: l10n.logout,
                  onPressed: session.logout,
                  icon: const Icon(Icons.logout),
                ),
              ],
            ),
            body: landscape
                ? Row(
                    children: [
                      SizedBox(width: 280, child: list),
                      Expanded(
                        child: selected == null
                            ? Center(child: Text(l10n.selectChat))
                            : ThreadView(
                                key: ValueKey(selected),
                                chats: chats,
                                channel: selected,
                              ),
                      ),
                    ],
                  )
                : selected == null
                ? list
                : ThreadView(
                    key: ValueKey(selected),
                    chats: chats,
                    channel: selected,
                  ),
          ),
        );
      },
    );
  }
}

class _ChannelList extends StatelessWidget {
  const _ChannelList({required this.chats});

  final ChatsController chats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (chats.channelsLoading && chats.channels.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (chats.channelsError != null && chats.channels.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(chatErrorText(l10n, chats.channelsError!)),
            TextButton(
              onPressed: chats.refreshChannels,
              child: Text(l10n.retry),
            ),
          ],
        ),
      );
    }
    if (chats.channels.isEmpty) {
      return Center(child: Text(l10n.emptyChannels));
    }
    final tiles = RefreshIndicator(
      onRefresh: chats.refreshChannels,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: chats.channels.length,
        itemBuilder: (context, index) {
          final channel = chats.channels[index];
          return ListTile(
            selected: channel == chats.selected,
            leading: const Icon(Icons.tag),
            title: Text(channel),
            onTap: () => chats.select(channel),
          );
        },
      ),
    );
    final error = chats.channelsError;
    if (error == null) return tiles;
    return Column(
      children: [
        MaterialBanner(
          content: Text(chatErrorText(l10n, error)),
          actions: [
            TextButton(
              onPressed: chats.refreshChannels,
              child: Text(l10n.retry),
            ),
          ],
        ),
        Expanded(child: tiles),
      ],
    );
  }
}
