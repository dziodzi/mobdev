import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../l10n/app_localizations.dart';
import '../data/account_store.dart';
import '../data/chat_gateway.dart';
import '../data/draft_store.dart';
import '../data/local_notifier.dart';
import '../data/media_cache.dart';
import '../data/session_store.dart';
import 'channels_page.dart';
import 'chats_controller.dart';
import 'login_page.dart';
import 'session_controller.dart';

class ChatApp extends StatefulWidget {
  const ChatApp({
    super.key,
    required this.gateway,
    required this.sessionStore,
    required this.drafts,
    required this.account,
    required this.media,
    required this.notifier,
    this.locale,
  });

  final ChatGateway gateway;
  final SessionStore sessionStore;
  final DraftStore drafts;
  final AccountStore account;
  final MediaCache media;
  final LocalNotifier notifier;
  final Locale? locale;

  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> with WidgetsBindingObserver {
  late final SessionController _session = SessionController(
    gateway: widget.gateway,
    store: widget.sessionStore,
    drafts: widget.drafts,
    account: widget.account,
    media: widget.media,
    notifier: widget.notifier,
  );
  ChatsController? _chats;
  String? _pendingChannel;
  String? _pendingUser;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_onSession);
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await widget.notifier.init(onTap: _onNotificationTap);
    final launchChannel = await widget.notifier.launchChannel();
    if (launchChannel != null) {
      _pendingChannel = launchChannel;
      _pendingUser = _session.user;
    }
    await _session.restore();
    if (_pendingChannel != null && _session.user != null) {
      _pendingUser ??= _session.user;
    }
    _applyPendingChannel();
  }

  void _onNotificationTap(String channel) {
    _pendingChannel = channel;
    _pendingUser = _session.user ?? _pendingUser;
    _applyPendingChannel();
  }

  void _applyPendingChannel() {
    final channel = _pendingChannel;
    final chats = _chats;
    final user = _session.user;
    if (channel == null || chats == null || user == null) return;
    if (_pendingUser != null && _pendingUser != user) {
      _pendingChannel = null;
      _pendingUser = null;
      return;
    }
    _pendingChannel = null;
    _pendingUser = null;
    unawaited(chats.select(channel));
  }

  void _onSession() {
    if (!mounted) return;
    ChatsController? closing;
    if (_session.user == null) {
      closing = _chats;
      _chats = null;
    } else {
      _chats ??= ChatsController(
        session: _session,
        gateway: widget.gateway,
        drafts: widget.drafts,
        account: widget.account,
        media: widget.media,
        notifier: widget.notifier,
        notificationBody: (count) {
          final locale = widget.locale ?? const Locale('ru');
          return lookupAppLocalizations(locale).notificationBody(count);
        },
      );
      unawaited(_chats!.start());
      _pendingUser ??= _session.user;
      _applyPendingChannel();
    }
    setState(() {});
    if (closing != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => closing!.dispose());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_chats?.pollNow());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.removeListener(_onSession);
    _chats?.dispose();
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chats = _chats;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      locale: widget.locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      localeResolutionCallback: (locale, supported) {
        if (locale != null) {
          for (final item in supported) {
            if (item.languageCode == locale.languageCode) return item;
          }
        }
        return const Locale('ru');
      },
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B6B4A)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1B6B4A),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: _session.restoring
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _session.user == null || chats == null
          ? LoginPage(session: _session)
          : ChannelsPage(session: _session, chats: chats),
    );
  }
}
