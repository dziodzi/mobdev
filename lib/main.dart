import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'data/chat_api.dart';
import 'data/local_store.dart';
import 'state/chat_store.dart';
import 'l10n/app_localizations.dart';
import 'ui/screens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final api = ChatApi(http.Client());
  final store = ChatStore(api, LocalStore(const FlutterSecureStorage()));
  store.bootstrap();
  runApp(ChangeNotifierProvider.value(value: store, child: const ChatApp()));
}

class ChatApp extends StatelessWidget {
  const ChatApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Каналы',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF335DB5)),
      useMaterial3: true,
    ),
    locale: const Locale('ru'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Consumer<ChatStore>(
      builder: (context, store, _) {
        if (store.booting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return store.loggedIn ? const ChatHome() : const LoginScreen();
      },
    ),
  );
}
