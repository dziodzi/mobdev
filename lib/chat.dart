part of 'main.dart';

class Chat extends StatefulWidget {
  final ChatState model;
  final Room room;
  const Chat(this.model, this.room, {super.key});
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  Room get r => widget.room;
  ChatState get m => widget.model;
  late final editor = TextEditingController(text: r.draft);
  late final scroll = ScrollController(
    initialScrollOffset: r.offset,
    keepScrollOffset: false,
  )..addListener(remember);
  void remember() {
    if (scroll.hasClients) r.offset = scroll.offset;
  }

  @override
  void dispose() {
    scroll.dispose();
    editor.dispose();
    super.dispose();
  }

  Future<void> retry() async {
    final s = context.s;
    final yes = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        content: Text(s.warn),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.retry),
          ),
        ],
      ),
    );
    if (yes == true && mounted) m.send(r, retry: true);
  }

  void open(String link) {
    m.fetch(link, true);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(
                  child: InteractiveViewer(
                    maxScale: 6,
                    child: Center(child: Picture(m, link, true)),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: IconButton.filledTonal(
                    tooltip: context.s.close,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (editor.text != r.draft) {
      editor.value = TextEditingValue(
        text: r.draft,
        selection: TextSelection.collapsed(offset: r.draft.length),
      );
    }
    final compact =
        MediaQuery.viewInsetsOf(context).bottom > 0 &&
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final history = r.history;
    final pending = r.pending != null;
    return Scaffold(
      appBar: compact
          ? null
          : AppBar(
              leading: BackButton(onPressed: () => Navigator.pop(context)),
              title: Text(r.name, overflow: TextOverflow.ellipsis),
              actions: [
                IconButton(
                  tooltip: s.refresh,
                  onPressed: r.loading ? null : () => m.load(r),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            if (r.loading) const LinearProgressIndicator(),
            if (r.error != null && !compact)
              TextButton(
                onPressed: () => m.load(r, older: r.olderFailed),
                child: Text('${context.reason(r.error!)} · ${s.retry}'),
              ),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                reverse: true,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                itemCount: history.length + (pending ? 1 : 0) + 1,
                itemBuilder: (context, index) {
                  if (index == 0 && pending) {
                    return bubble(m.user, r.pending!, pending: true);
                  }
                  final i = index - (pending ? 1 : 0);
                  if (i == history.length) {
                    if (r.loading || r.error != null) {
                      return const SizedBox.shrink();
                    }
                    if (history.isEmpty) return Center(child: Text(s.none));
                    return r.more
                        ? TextButton(
                            onPressed: () => m.load(r, older: true),
                            child: Text(s.older),
                          )
                        : const SizedBox.shrink();
                  }
                  final msg = history[i];
                  return bubble(
                    msg.author,
                    msg.text,
                    link: msg.link,
                    id: msg.id,
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  if (compact)
                    IconButton(
                      tooltip: s.close,
                      onPressed: () => FocusScope.of(context).unfocus(),
                      icon: const Icon(Icons.keyboard_hide),
                    ),
                  Expanded(
                    child: TextField(
                      controller: editor,
                      onChanged: (v) => m.edit(r, v),
                      minLines: 1,
                      maxLines: compact ? 1 : 3,
                      decoration: InputDecoration(hintText: s.message),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: s.send,
                    onPressed: pending || r.draft.trim().isEmpty
                        ? null
                        : () {
                            m.send(r);
                            if (scroll.hasClients) scroll.jumpTo(0);
                          },
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget bubble(
    String author,
    String text, {
    String? link,
    int? id,
    bool pending = false,
  }) {
    final mine = author == m.user,
        s = context.s,
        colors = Theme.of(context).colorScheme;
    return Align(
      key: ValueKey(id),
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .86,
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: mine ? colors.primaryContainer : Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!mine)
                  Text(
                    author,
                    style: TextStyle(
                      color: colors.primary,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                if (link == null)
                  Text(text, style: const TextStyle(fontSize: 16))
                else
                  Semantics(
                    label: s.photo,
                    button: true,
                    child: GestureDetector(
                      onTap: () => open(link),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(
                          width: 260,
                          height: 156,
                          child: Picture(m, link, false),
                        ),
                      ),
                    ),
                  ),
                if (mine)
                  Text(
                    !pending
                        ? s.sent
                        : r.sending
                        ? s.sending
                        : s.failed,
                    style: TextStyle(
                      fontSize: 12,
                      color: pending && !r.sending
                          ? colors.error
                          : colors.primary,
                    ),
                  ),
                if (pending && !r.sending) ...[
                  if (r.sendError != null) Text(context.reason(r.sendError!)),
                  Wrap(
                    children: [
                      TextButton(onPressed: retry, child: Text(s.retry)),
                      TextButton(
                        onPressed: () => m.recover(r),
                        child: Text(s.edit),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Picture extends StatelessWidget {
  final ChatState m;
  final String link;
  final bool full;
  const Picture(this.m, this.link, this.full, {super.key});
  @override
  Widget build(BuildContext context) {
    Widget retry() => TextButton.icon(
      style: full ? TextButton.styleFrom(foregroundColor: Colors.white) : null,
      onPressed: () => m.fetch(link, full, retry: true),
      icon: const Icon(Icons.broken_image_outlined),
      label: Text(context.s.retry),
    );
    return ListenableBuilder(
      listenable: m,
      builder: (_, _) => FutureBuilder(
        future: m.pictures['$full:$link'],
        builder: (context, snapshot) {
          if (snapshot.hasError) return retry();
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return Image.memory(
            snapshot.data!,
            fit: full ? BoxFit.contain : BoxFit.cover,
            errorBuilder: (_, _, _) => retry(),
          );
        },
      ),
    );
  }
}
