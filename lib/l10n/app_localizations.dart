import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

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
/// import 'l10n/app_localizations.dart';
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
  static const List<Locale> supportedLocales = <Locale>[Locale('ru')];

  /// No description provided for @live.
  ///
  /// In ru, this message translates to:
  /// **'Вход на faerytea.name'**
  String get live;

  /// No description provided for @app.
  ///
  /// In ru, this message translates to:
  /// **'Каналы'**
  String get app;

  /// No description provided for @intro.
  ///
  /// In ru, this message translates to:
  /// **'Войдите, чтобы продолжить общение'**
  String get intro;

  /// No description provided for @user.
  ///
  /// In ru, this message translates to:
  /// **'Логин'**
  String get user;

  /// No description provided for @password.
  ///
  /// In ru, this message translates to:
  /// **'Пароль'**
  String get password;

  /// No description provided for @login.
  ///
  /// In ru, this message translates to:
  /// **'Войти'**
  String get login;

  /// No description provided for @logout.
  ///
  /// In ru, this message translates to:
  /// **'Выйти'**
  String get logout;

  /// No description provided for @bad.
  ///
  /// In ru, this message translates to:
  /// **'Неверный логин или пароль'**
  String get bad;

  /// No description provided for @offline.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось связаться с сервером'**
  String get offline;

  /// No description provided for @server.
  ///
  /// In ru, this message translates to:
  /// **'Сервис временно недоступен'**
  String get server;

  /// No description provided for @storage.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить данные на устройстве'**
  String get storage;

  /// No description provided for @expired.
  ///
  /// In ru, this message translates to:
  /// **'Сессия истекла. Войдите снова'**
  String get expired;

  /// No description provided for @empty.
  ///
  /// In ru, this message translates to:
  /// **'Каналов пока нет'**
  String get empty;

  /// No description provided for @pick.
  ///
  /// In ru, this message translates to:
  /// **'Выберите чат'**
  String get pick;

  /// No description provided for @none.
  ///
  /// In ru, this message translates to:
  /// **'Сообщений пока нет'**
  String get none;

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

  /// No description provided for @older.
  ///
  /// In ru, this message translates to:
  /// **'Ранние сообщения'**
  String get older;

  /// No description provided for @message.
  ///
  /// In ru, this message translates to:
  /// **'Сообщение'**
  String get message;

  /// No description provided for @send.
  ///
  /// In ru, this message translates to:
  /// **'Отправить'**
  String get send;

  /// No description provided for @sent.
  ///
  /// In ru, this message translates to:
  /// **'Отправлено'**
  String get sent;

  /// No description provided for @sending.
  ///
  /// In ru, this message translates to:
  /// **'Отправляется'**
  String get sending;

  /// No description provided for @failed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось подтвердить отправку'**
  String get failed;

  /// No description provided for @edit.
  ///
  /// In ru, this message translates to:
  /// **'Вернуть в редактор'**
  String get edit;

  /// No description provided for @warn.
  ///
  /// In ru, this message translates to:
  /// **'Сообщение могло быть доставлено. Повторная отправка может создать копию.'**
  String get warn;

  /// No description provided for @cancel.
  ///
  /// In ru, this message translates to:
  /// **'Отмена'**
  String get cancel;

  /// No description provided for @photo.
  ///
  /// In ru, this message translates to:
  /// **'Открыть изображение'**
  String get photo;

  /// No description provided for @close.
  ///
  /// In ru, this message translates to:
  /// **'Закрыть'**
  String get close;

  /// No description provided for @draft.
  ///
  /// In ru, this message translates to:
  /// **'Черновик'**
  String get draft;

  /// No description provided for @back.
  ///
  /// In ru, this message translates to:
  /// **'К каналам'**
  String get back;

  /// No description provided for @demo.
  ///
  /// In ru, this message translates to:
  /// **'Деморежим'**
  String get demo;

  /// No description provided for @network.
  ///
  /// In ru, this message translates to:
  /// **'Сеть'**
  String get network;

  /// No description provided for @expire.
  ///
  /// In ru, this message translates to:
  /// **'Завершить сессию на сервере'**
  String get expire;

  /// No description provided for @lost.
  ///
  /// In ru, this message translates to:
  /// **'Потерять ответ при отправке'**
  String get lost;

  /// No description provided for @cached.
  ///
  /// In ru, this message translates to:
  /// **'Сохранённые данные'**
  String get cached;

  /// No description provided for @notLoaded.
  ///
  /// In ru, this message translates to:
  /// **'Этот чат ещё не загружен'**
  String get notLoaded;

  /// No description provided for @needNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Для загрузки изображения нужен интернет'**
  String get needNetwork;

  /// No description provided for @newMessages.
  ///
  /// In ru, this message translates to:
  /// **'Новые сообщения'**
  String get newMessages;

  /// No description provided for @inbound.
  ///
  /// In ru, this message translates to:
  /// **'Новые сообщения · {count}'**
  String inbound(Object count);

  /// No description provided for @queued.
  ///
  /// In ru, this message translates to:
  /// **'В очереди'**
  String get queued;

  /// No description provided for @change.
  ///
  /// In ru, this message translates to:
  /// **'Изменить'**
  String get change;

  /// No description provided for @remove.
  ///
  /// In ru, this message translates to:
  /// **'Убрать из очереди'**
  String get remove;

  /// No description provided for @save.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить'**
  String get save;

  /// No description provided for @enable.
  ///
  /// In ru, this message translates to:
  /// **'Включить уведомления'**
  String get enable;

  /// No description provided for @disable.
  ///
  /// In ru, this message translates to:
  /// **'Отключить уведомления'**
  String get disable;

  /// No description provided for @muted.
  ///
  /// In ru, this message translates to:
  /// **'Без звука'**
  String get muted;

  /// No description provided for @mute.
  ///
  /// In ru, this message translates to:
  /// **'Отключить уведомления канала'**
  String get mute;

  /// No description provided for @unmute.
  ///
  /// In ru, this message translates to:
  /// **'Включить уведомления канала'**
  String get unmute;

  /// No description provided for @denied.
  ///
  /// In ru, this message translates to:
  /// **'Разрешите уведомления в настройках iPhone. Счётчики продолжают работать.'**
  String get denied;

  /// No description provided for @simulate.
  ///
  /// In ru, this message translates to:
  /// **'Два сообщения в «Дизайн»'**
  String get simulate;

  /// No description provided for @another.
  ///
  /// In ru, this message translates to:
  /// **'Два сообщения в «Книги»'**
  String get another;

  /// No description provided for @check.
  ///
  /// In ru, this message translates to:
  /// **'Проверить обновления'**
  String get check;

  /// No description provided for @incomingText.
  ///
  /// In ru, this message translates to:
  /// **'Есть новая версия макета'**
  String get incomingText;

  /// No description provided for @incomingQuestion.
  ///
  /// In ru, this message translates to:
  /// **'Посмотришь сегодня?'**
  String get incomingQuestion;

  /// No description provided for @unknownHelp.
  ///
  /// In ru, this message translates to:
  /// **'Проверьте историю. Удаление из очереди не удаляет сообщение с сервера.'**
  String get unknownHelp;

  /// No description provided for @offlineMode.
  ///
  /// In ru, this message translates to:
  /// **'Сеть отключена'**
  String get offlineMode;

  /// No description provided for @notifyError.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось показать уведомление'**
  String get notifyError;

  /// No description provided for @editQueued.
  ///
  /// In ru, this message translates to:
  /// **'Изменить сообщение'**
  String get editQueued;

  /// No description provided for @waiting.
  ///
  /// In ru, this message translates to:
  /// **'Сначала проверьте отправку предыдущего сообщения'**
  String get waiting;

  /// No description provided for @refreshing.
  ///
  /// In ru, this message translates to:
  /// **'Обновление…'**
  String get refreshing;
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
      <String>['ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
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
