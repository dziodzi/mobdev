import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'contact_repository.dart';
import 'contacts_page.dart';
import 'l10n/generated/app_localizations.dart';

void main() => runApp(const ContactsApp());

class ContactsApp extends StatelessWidget {
  const ContactsApp({super.key, this.repository = const ContactRepository()});

  final ContactRepository repository;

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF146858);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.contacts,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      restorationScopeId: 'contacts-app',
      theme: ThemeData(colorSchemeSeed: seedColor),
      darkTheme: ThemeData(
        colorSchemeSeed: seedColor,
        brightness: Brightness.dark,
      ),
      home: ContactsPage(repository: repository),
    );
  }
}
