import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../l10n/app_localizations.dart';
import '../data/chat_gateway.dart';
import '../data/draft_store.dart';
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
    this.locale,
  });

  final ChatGateway gateway;
  final SessionStore sessionStore;
  final DraftStore drafts;
  final Locale? locale;

  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> {
  late final SessionController _session = SessionController(
    gateway: widget.gateway,
    store: widget.sessionStore,
    drafts: widget.drafts,
  );
  ChatsController? _chats;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    unawaited(_session.restore());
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
      );
      unawaited(_chats!.start());
    }
    setState(() {});
    if (closing != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => closing!.dispose());
    }
  }

  @override
  void dispose() {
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
