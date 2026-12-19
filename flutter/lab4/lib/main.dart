import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/api/chat_socket_impl.dart';
import 'data/api/dio_factory.dart';
import 'data/api/image_downloader.dart';
import 'data/notifications/chat_notifier.dart';
import 'data/storage/auth_storage.dart';
import 'data/storage/cache_file_system.dart';
import 'data/storage/draft_storage.dart';
import 'data/storage/image_cache_store.dart';
import 'data/storage/message_cache_store.dart';
import 'data/storage/notification_store.dart';
import 'data/storage/prefs_outgoing_storage.dart';
import 'state/notification_payload.dart';
import 'state/session.dart';
import 'state/workspace.dart';

/// Точка входа. Конкретные реализации хранилищ и сети подставляются здесь,
/// чтобы UI и контроллеры не зависели от платформы.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final dio = createDio();
  final api = createChatApi(dio: dio);
  // Токен хранится только в защищённом хранилище (Android Keystore), а
  // пароль не сохраняется вовсе.
  final authStorage = SecureAuthStorage();

  // Каталог приложения для кэша сообщений и картинок (офлайн-переписка).
  final supportDir = await getApplicationSupportDirectory();
  final fs = IoFileSystem(supportDir.path);

  final notifier = LocalChatNotifier();
  await notifier.init();
  await notifier.configureChannel(
    id: notificationsSystemChannelId,
    name: notificationsChannelName,
    description: notificationsChannelDescription,
  );

  runApp(
    ProviderScope(
      overrides: [
        authStorageProvider.overrideWithValue(authStorage),
        chatApiProvider.overrideWithValue(api),
        draftStorageProvider.overrideWithValue(PrefsDraftStorage(prefs)),
        outgoingStorageProvider.overrideWithValue(PrefsOutgoingStorage(prefs)),
        notificationStoreProvider.overrideWithValue(
          PrefsNotificationStore(prefs),
        ),
        messageCacheProvider.overrideWithValue(FileMessageCacheStore(fs)),
        imageCacheProvider.overrideWithValue(FileImageCacheStore(fs)),
        chatNotifierProvider.overrideWithValue(notifier),
        imageDownloaderProvider.overrideWithValue(DioImageDownloader(dio)),
        socketFactoryProvider.overrideWithValue(() => WebChatSocket()),
        wsBaseUrlProvider.overrideWithValue(wsBaseUrl),
      ],
      child: const ChatApp(),
    ),
  );
}
