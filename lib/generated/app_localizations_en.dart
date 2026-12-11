// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Contacts';

  @override
  String get searchHint => 'Search by name';

  @override
  String get sortAscending => 'A → Z';

  @override
  String get sortDescending => 'Z → A';

  @override
  String foundCount(int count) {
    return 'Found: $count';
  }

  @override
  String get loading => 'Loading contacts…';

  @override
  String get permissionTitle => 'Contacts access needed';

  @override
  String get permissionDescription =>
      'Allow reading contacts to view your address book.';

  @override
  String get permissionDenied => 'Contacts access was not granted.';

  @override
  String get requestPermission => 'Request access';

  @override
  String get openSettings => 'Open settings';

  @override
  String get emptyContacts => 'Your address book is empty.';

  @override
  String get emptySearch => 'No contacts match your search.';

  @override
  String get readError => 'Could not read contacts.';

  @override
  String get retry => 'Try again';

  @override
  String get refresh => 'Refresh';

  @override
  String get noName => 'No name';

  @override
  String get noPhone => 'No phone number';

  @override
  String get hasEmail => 'Has email';

  @override
  String get detailsTitle => 'Contact';

  @override
  String get phones => 'Phone numbers';

  @override
  String get emails => 'Email';

  @override
  String get moreInformation => 'More information';

  @override
  String get organization => 'Organization';

  @override
  String get department => 'Department';

  @override
  String get jobTitle => 'Job title';

  @override
  String get address => 'Address';

  @override
  String get birthday => 'Birthday';

  @override
  String get note => 'Note';

  @override
  String get website => 'Website';
}
