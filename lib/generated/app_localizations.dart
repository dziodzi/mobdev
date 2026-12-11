import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ru'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In ru, this message translates to:
  /// **'Контакты'**
  String get appTitle;

  /// No description provided for @searchHint.
  ///
  /// In ru, this message translates to:
  /// **'Поиск по имени'**
  String get searchHint;

  /// No description provided for @sortAscending.
  ///
  /// In ru, this message translates to:
  /// **'А → Я'**
  String get sortAscending;

  /// No description provided for @sortDescending.
  ///
  /// In ru, this message translates to:
  /// **'Я → А'**
  String get sortDescending;

  /// No description provided for @foundCount.
  ///
  /// In ru, this message translates to:
  /// **'Найдено: {count}'**
  String foundCount(int count);

  /// No description provided for @loading.
  ///
  /// In ru, this message translates to:
  /// **'Загрузка контактов…'**
  String get loading;

  /// No description provided for @permissionTitle.
  ///
  /// In ru, this message translates to:
  /// **'Нужен доступ к контактам'**
  String get permissionTitle;

  /// No description provided for @permissionDescription.
  ///
  /// In ru, this message translates to:
  /// **'Разрешите чтение контактов, чтобы увидеть адресную книгу.'**
  String get permissionDescription;

  /// No description provided for @permissionDenied.
  ///
  /// In ru, this message translates to:
  /// **'Доступ к контактам не предоставлен.'**
  String get permissionDenied;

  /// No description provided for @requestPermission.
  ///
  /// In ru, this message translates to:
  /// **'Запросить доступ'**
  String get requestPermission;

  /// No description provided for @openSettings.
  ///
  /// In ru, this message translates to:
  /// **'Открыть настройки'**
  String get openSettings;

  /// No description provided for @emptyContacts.
  ///
  /// In ru, this message translates to:
  /// **'В адресной книге пока нет контактов.'**
  String get emptyContacts;

  /// No description provided for @emptySearch.
  ///
  /// In ru, this message translates to:
  /// **'По вашему запросу ничего не найдено.'**
  String get emptySearch;

  /// No description provided for @readError.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось прочитать контакты.'**
  String get readError;

  /// No description provided for @retry.
  ///
  /// In ru, this message translates to:
  /// **'Повторить'**
  String get retry;

  /// No description provided for @refresh.
  ///
  /// In ru, this message translates to:
  /// **'Обновить'**
  String get refresh;

  /// No description provided for @noName.
  ///
  /// In ru, this message translates to:
  /// **'Без имени'**
  String get noName;

  /// No description provided for @noPhone.
  ///
  /// In ru, this message translates to:
  /// **'Номер телефона не указан'**
  String get noPhone;

  /// No description provided for @hasEmail.
  ///
  /// In ru, this message translates to:
  /// **'Есть email'**
  String get hasEmail;

  /// No description provided for @detailsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Контакт'**
  String get detailsTitle;

  /// No description provided for @phones.
  ///
  /// In ru, this message translates to:
  /// **'Телефоны'**
  String get phones;

  /// No description provided for @emails.
  ///
  /// In ru, this message translates to:
  /// **'Email'**
  String get emails;

  /// No description provided for @moreInformation.
  ///
  /// In ru, this message translates to:
  /// **'Дополнительная информация'**
  String get moreInformation;

  /// No description provided for @organization.
  ///
  /// In ru, this message translates to:
  /// **'Организация'**
  String get organization;

  /// No description provided for @department.
  ///
  /// In ru, this message translates to:
  /// **'Отдел'**
  String get department;

  /// No description provided for @jobTitle.
  ///
  /// In ru, this message translates to:
  /// **'Должность'**
  String get jobTitle;

  /// No description provided for @address.
  ///
  /// In ru, this message translates to:
  /// **'Адрес'**
  String get address;

  /// No description provided for @birthday.
  ///
  /// In ru, this message translates to:
  /// **'День рождения'**
  String get birthday;

  /// No description provided for @note.
  ///
  /// In ru, this message translates to:
  /// **'Заметка'**
  String get note;

  /// No description provided for @website.
  ///
  /// In ru, this message translates to:
  /// **'Сайт'**
  String get website;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ru':
      return AppLocalizationsRu();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
