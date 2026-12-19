import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'alerts.dart';
import 'api.dart';
import 'cache.dart';
import 'demo.dart';
import 'l10n/app_localizations.dart';
import 'state.dart';
import 'vault.dart';
part 'chat.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await LocalCache.open();
  final live = ChatState(Api(http.Client()), Vault('session'), db);
  final demo = Demo(db);
  await demo.restore();
  final sandbox = ChatState(Api(demo.client), Vault('demo'), db);
  await live.restore();
  await sandbox.restore();
  final mode = ValueNotifier(
    const bool.fromEnvironment('DEMO') ||
        (!live.authorized && sandbox.authorized),
  );
  await const Alerts().listen((owner, name) {
    final simulated = owner.startsWith('demo:');
    mode.value = simulated;
    (simulated ? sandbox : live).openFromAlert(owner, name);
  });
  runApp(
    ValueListenableBuilder<bool>(
      valueListenable: mode,
      builder: (_, enabled, _) => Channels(
        enabled ? sandbox : live,
        key: ValueKey(enabled),
        demo: enabled ? demo : null,
        switchMode: () => mode.value = !enabled,
      ),
    ),
  );
}

extension Strings on BuildContext {
  AppLocalizations get s => AppLocalizations.of(this)!;
  String reason(Failure e) => switch (e) {
    Failure.credentials => s.bad,
    Failure.expired => s.expired,
    Failure.network => s.offline,
    Failure.server => s.server,
    Failure.storage => s.storage,
  };
}

class Channels extends StatefulWidget {
  final ChatState model;
  final Demo? demo;
  final VoidCallback? switchMode;
  const Channels(this.model, {this.demo, this.switchMode, super.key});
  @override
  State<Channels> createState() => _ChannelsState();
}

class _ChannelsState extends State<Channels> {
  ChatState get model => widget.model;
  late final AppLifecycleListener life;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(
      onStateChange: (state) =>
          model.setActive(state == AppLifecycleState.resumed),
    );
    timer = Timer.periodic(const Duration(seconds: 30), (_) => model.check());
  }

  @override
  void dispose() {
    timer.cancel();
    life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff4248c5)),
      scaffoldBackgroundColor: const Color(0xfff6f7fc),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        centerTitle: true,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    home: ListenableBuilder(
      listenable: model,
      builder: (context, _) => Column(
        children: [
          if (model.storageError)
            SafeArea(
              bottom: false,
              child: Material(
                child: TextButton(
                  onPressed: model.save,
                  child: Text(context.s.storage),
                ),
              ),
            ),
          Expanded(
            child: model.authorized
                ? Home(model, widget.demo, key: ValueKey(model.routeVersion))
                : Login(model, widget.demo != null, widget.switchMode),
          ),
        ],
      ),
    ),
  );
}

class Login extends StatefulWidget {
  final ChatState model;
  final bool demo;
  final VoidCallback? switchMode;
  const Login(this.model, this.demo, this.switchMode, {super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  String user = '', password = '';
  @override
  Widget build(BuildContext context) {
    final s = context.s, m = widget.model;
    final submit = m.busy || user.trim().isEmpty || password.isEmpty
        ? null
        : () => m.login(user, password);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: CircleAvatar(
                      radius: 32,
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      child: const Icon(
                        Icons.forum_rounded,
                        size: 32,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    s.app,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 36,
                    ),
                  ),
                  Text(
                    widget.demo ? '${s.demo} · ${s.password} 1234' : s.intro,
                  ),
                  const SizedBox(height: 28),
                  TextField(
                    decoration: InputDecoration(
                      labelText: s.user,
                      prefixIcon: const Icon(Icons.person_outline),
                    ),
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    onChanged: (v) => setState(() => user = v),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    decoration: InputDecoration(
                      labelText: s.password,
                      prefixIcon: const Icon(Icons.lock_outline),
                    ),
                    obscureText: true,
                    onChanged: (v) => setState(() => password = v),
                    onSubmitted: (_) => submit?.call(),
                  ),
                  if (m.loginError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        context.reason(m.loginError!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: submit,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: m.busy
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(),
                            )
                          : Text(s.login),
                    ),
                  ),
                  if (widget.switchMode != null)
                    TextButton(
                      onPressed: m.busy ? null : widget.switchMode,
                      child: Text(widget.demo ? s.live : s.demo),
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

class Home extends StatelessWidget {
  final ChatState m;
  final Demo? demo;
  const Home(this.m, this.demo, {super.key});
  @override
  Widget build(BuildContext context) {
    final room = m.current;
    Widget layout(Room? r) => LayoutBuilder(
      builder: (context, bounds) {
        final wide =
            bounds.maxWidth > bounds.maxHeight && bounds.maxWidth >= 550;
        final chat = r == null
            ? Center(child: Text(context.s.pick))
            : Chat(m, r, key: ValueKey(r));
        if (!wide) return r == null ? Rooms(m, demo) : chat;
        return Scaffold(
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            top: false,
            bottom: false,
            child: Row(
              children: [
                Expanded(flex: 4, child: Rooms(m, demo)),
                const VerticalDivider(width: 1),
                Expanded(flex: 7, child: chat),
              ],
            ),
          ),
        );
      },
    );

    return NavigatorPopHandler(
      onPopWithResult: (result) {
        if (m.current != null) m.select(null);
      },
      child: Navigator(
        pages: [
          MaterialPage(key: const ValueKey('root'), child: layout(null)),
          if (room != null)
            MaterialPage(key: const ValueKey('room'), child: layout(room)),
        ],
        onDidRemovePage: (page) {
          if (page.key == const ValueKey('room') && m.current != null) {
            m.select(null);
          }
        },
      ),
    );
  }
}

class Rooms extends StatelessWidget {
  final ChatState m;
  final Demo? demo;
  const Rooms(this.m, this.demo, {super.key});
  Future<void> simulate(Demo d, String name, List<String> lines) async {
    final r = m.room(name);
    if (r.latest == null) await m.load(r, probe: true);
    await d.receive(name, lines);
    if (m.authorized) await m.load(r, probe: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s, d = demo;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(s.app),
        actions: [
          if (d != null)
            PopupMenuButton<int>(
              tooltip: s.demo,
              onSelected: (i) {
                if (i == 0) {
                  d.online = !d.online;
                  unawaited(d.save());
                  m.check();
                }
                if (i == 1) d.lose = true;
                if (i == 3 || i == 4) {
                  final name = Demo.names[i == 3 ? 0 : 5];
                  simulate(d, name, [s.incomingText, s.incomingQuestion]);
                }
                if (i == 2) {
                  d.expired = true;
                  m.refresh();
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: 0,
                  checked: d.online,
                  child: Text(s.network),
                ),
                PopupMenuItem(
                  value: 3,
                  enabled: d.online,
                  child: Text(s.simulate),
                ),
                PopupMenuItem(
                  value: 4,
                  enabled: d.online,
                  child: Text(s.another),
                ),
                PopupMenuItem(value: 1, child: Text(s.lost)),
                PopupMenuItem(value: 2, child: Text(s.expire)),
              ],
            ),
          IconButton(
            tooltip: s.logout,
            onPressed: () {
              d?.reset();
              m.logout();
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: m.check,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.user,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: m.enabled ? s.disable : s.enable,
                    onPressed: m.toggleAlerts,
                    icon: Icon(
                      m.enabled
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_none,
                    ),
                  ),
                  IconButton(
                    tooltip: s.check,
                    onPressed: m.check,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (m.denied || m.notificationError)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(m.denied ? s.denied : s.notifyError),
                ),
              if (m.loading) const LinearProgressIndicator(),
              if (m.error != null)
                TextButton(
                  onPressed: m.check,
                  child: Text(
                    [
                      if (m.names.isNotEmpty) s.cached,
                      context.reason(m.error!),
                      s.retry,
                    ].join(' · '),
                  ),
                ),
              if (!m.loading && m.error == null && m.names.isEmpty)
                Center(child: Text(s.empty)),
              for (final name in m.names)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: m.current?.name == name
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                      ),
                      horizontalTitleGap: 8,
                      leading: CircleAvatar(
                        radius: 17,
                        child: Icon(
                          (m.rooms[name]?.muted ?? false)
                              ? Icons.notifications_off_outlined
                              : Icons.tag,
                          size: 19,
                        ),
                      ),
                      trailing: (m.rooms[name]?.unread ?? 0) > 0
                          ? Badge.count(count: m.rooms[name]!.unread)
                          : null,
                      title: Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: m.current?.name == name,
                      subtitle: (m.rooms[name]?.queue.isNotEmpty ?? false)
                          ? Text('${s.queued} · ${m.rooms[name]!.queue.length}')
                          : (m.rooms[name]?.draft.isNotEmpty ?? false)
                          ? Text(s.draft)
                          : null,
                      onTap: () => m.select(name),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
