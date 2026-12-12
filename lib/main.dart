import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/data/account_store.dart';
import 'src/data/chat_api.dart';
import 'src/data/draft_store.dart';
import 'src/data/local_notifier.dart';
import 'src/data/media_cache.dart';
import 'src/data/secure_session_store.dart';
import 'src/presentation/chat_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  final notifier = FlutterLocalNotifier();
  runApp(
    ChatApp(
      gateway: ChatApi(),
      sessionStore: SecureSessionStore(),
      drafts: PreferencesDraftStore(preferences),
      account: PreferencesAccountStore(preferences),
      media: FileMediaCache(),
      notifier: notifier,
    ),
  );
}
