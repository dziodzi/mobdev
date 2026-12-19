import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/api/chat_socket_impl.dart';
import 'data/api/dio_factory.dart';
import 'data/storage/auth_storage.dart';
import 'data/storage/draft_storage.dart';
import 'data/storage/prefs_outgoing_storage.dart';
import 'state/session.dart';
import 'state/workspace.dart';

/// Точка входа. Конкретные реализации хранилищ и сети подставляются здесь,
/// чтобы UI и контроллеры не зависели от платформы.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final api = createChatApi();
  // Токен хранится только в защищённом хранилище (Android Keystore), а
  // пароль не сохраняется вовсе.
  final authStorage = SecureAuthStorage();

  runApp(
    ProviderScope(
      overrides: [
        authStorageProvider.overrideWithValue(authStorage),
        chatApiProvider.overrideWithValue(api),
        draftStorageProvider.overrideWithValue(PrefsDraftStorage(prefs)),
        outgoingStorageProvider.overrideWithValue(PrefsOutgoingStorage(prefs)),
        socketFactoryProvider.overrideWithValue(() => WebChatSocket()),
        wsBaseUrlProvider.overrideWithValue(wsBaseUrl),
      ],
      child: const ChatApp(),
    ),
  );
}
