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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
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

  /// No description provided for @appTitle.
  ///
  /// In ru, this message translates to:
  /// **'Чаты'**
  String get appTitle;

  /// No description provided for @loginTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вход'**
  String get loginTitle;

  /// No description provided for @loginUsernameLabel.
  ///
  /// In ru, this message translates to:
  /// **'Логин'**
  String get loginUsernameLabel;

  /// No description provided for @loginPasswordLabel.
  ///
  /// In ru, this message translates to:
  /// **'Пароль'**
  String get loginPasswordLabel;

  /// No description provided for @loginSubmit.
  ///
  /// In ru, this message translates to:
  /// **'Войти'**
  String get loginSubmit;

  /// No description provided for @loginHidePassword.
  ///
  /// In ru, this message translates to:
  /// **'Скрыть пароль'**
  String get loginHidePassword;

  /// No description provided for @loginShowPassword.
  ///
  /// In ru, this message translates to:
  /// **'Показать пароль'**
  String get loginShowPassword;

  /// No description provided for @loginErrorInvalid.
  ///
  /// In ru, this message translates to:
  /// **'Неверный логин или пароль'**
  String get loginErrorInvalid;

  /// No description provided for @loginErrorNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось связаться с сервером'**
  String get loginErrorNetwork;

  /// No description provided for @loginErrorServer.
  ///
  /// In ru, this message translates to:
  /// **'Сервис временно недоступен'**
  String get loginErrorServer;

  /// No description provided for @loginErrorEmpty.
  ///
  /// In ru, this message translates to:
  /// **'Введите логин и пароль'**
  String get loginErrorEmpty;

  /// No description provided for @sessionExpired.
  ///
  /// In ru, this message translates to:
  /// **'Сессия истекла. Войдите снова.'**
  String get sessionExpired;

  /// No description provided for @chatsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Чаты'**
  String get chatsTitle;

  /// No description provided for @chatsEmpty.
  ///
  /// In ru, this message translates to:
  /// **'Каналов пока нет'**
  String get chatsEmpty;

  /// No description provided for @chatsErrorNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось связаться с сервером'**
  String get chatsErrorNetwork;

  /// No description provided for @chatsErrorServer.
  ///
  /// In ru, this message translates to:
  /// **'Сервис временно недоступен'**
  String get chatsErrorServer;

  /// No description provided for @chatsErrorAuth.
  ///
  /// In ru, this message translates to:
  /// **'Сессия истекла. Войдите снова.'**
  String get chatsErrorAuth;

  /// No description provided for @chatsRetry.
  ///
  /// In ru, this message translates to:
  /// **'Повторить'**
  String get chatsRetry;

  /// No description provided for @chatsRefresh.
  ///
  /// In ru, this message translates to:
  /// **'Обновить список каналов'**
  String get chatsRefresh;

  /// No description provided for @chatCreate.
  ///
  /// In ru, this message translates to:
  /// **'Создать чат'**
  String get chatCreate;

  /// No description provided for @chatCreateTitle.
  ///
  /// In ru, this message translates to:
  /// **'Новый чат'**
  String get chatCreateTitle;

  /// No description provided for @chatCreateHint.
  ///
  /// In ru, this message translates to:
  /// **'Название канала, например my_chat'**
  String get chatCreateHint;

  /// No description provided for @chatCreateHelper.
  ///
  /// In ru, this message translates to:
  /// **'Канал получит имя <название>@channel'**
  String get chatCreateHelper;

  /// No description provided for @chatCreateInvalid.
  ///
  /// In ru, this message translates to:
  /// **'Недопустимое название: буквы, цифры, _ и -, без пробелов'**
  String get chatCreateInvalid;

  /// No description provided for @chatCreateExists.
  ///
  /// In ru, this message translates to:
  /// **'Такой чат уже есть'**
  String get chatCreateExists;

  /// No description provided for @chatCreateNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось связаться с сервером'**
  String get chatCreateNetwork;

  /// No description provided for @chatCreateServer.
  ///
  /// In ru, this message translates to:
  /// **'Сервис временно недоступен'**
  String get chatCreateServer;

  /// No description provided for @chatCreateCancel.
  ///
  /// In ru, this message translates to:
  /// **'Отмена'**
  String get chatCreateCancel;

  /// No description provided for @chatCreateConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Создать'**
  String get chatCreateConfirm;

  /// No description provided for @logout.
  ///
  /// In ru, this message translates to:
  /// **'Выйти'**
  String get logout;

  /// No description provided for @logoutConfirmTitle.
  ///
  /// In ru, this message translates to:
  /// **'Выйти из аккаунта?'**
  String get logoutConfirmTitle;

  /// No description provided for @logoutConfirmText.
  ///
  /// In ru, this message translates to:
  /// **'Сохранённые данные входа, переписка, очередь исходящих, черновики и уведомления будут удалены с устройства.'**
  String get logoutConfirmText;

  /// No description provided for @logoutConfirmYes.
  ///
  /// In ru, this message translates to:
  /// **'Выйти'**
  String get logoutConfirmYes;

  /// No description provided for @logoutConfirmNo.
  ///
  /// In ru, this message translates to:
  /// **'Отмена'**
  String get logoutConfirmNo;

  /// No description provided for @selectChat.
  ///
  /// In ru, this message translates to:
  /// **'Выберите чат'**
  String get selectChat;

  /// No description provided for @chatBack.
  ///
  /// In ru, this message translates to:
  /// **'К списку чатов'**
  String get chatBack;

  /// No description provided for @chatRefresh.
  ///
  /// In ru, this message translates to:
  /// **'Обновить сообщения'**
  String get chatRefresh;

  /// No description provided for @chatMessageHint.
  ///
  /// In ru, this message translates to:
  /// **'Сообщение'**
  String get chatMessageHint;

  /// No description provided for @chatSend.
  ///
  /// In ru, this message translates to:
  /// **'Отправить'**
  String get chatSend;

  /// No description provided for @chatLoadOlder.
  ///
  /// In ru, this message translates to:
  /// **'Загрузить ещё'**
  String get chatLoadOlder;

  /// No description provided for @chatLoadingOlder.
  ///
  /// In ru, this message translates to:
  /// **'Загрузка…'**
  String get chatLoadingOlder;

  /// No description provided for @chatOlderErrorNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось загрузить предыдущие сообщения: нет связи с сервером'**
  String get chatOlderErrorNetwork;

  /// No description provided for @chatOlderErrorServer.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось загрузить предыдущие сообщения: сервис недоступен'**
  String get chatOlderErrorServer;

  /// No description provided for @chatOlderErrorAuth.
  ///
  /// In ru, this message translates to:
  /// **'Сессия истекла. Войдите снова.'**
  String get chatOlderErrorAuth;

  /// No description provided for @chatBeginning.
  ///
  /// In ru, this message translates to:
  /// **'Начало истории'**
  String get chatBeginning;

  /// No description provided for @chatEmpty.
  ///
  /// In ru, this message translates to:
  /// **'В канале пока нет сообщений'**
  String get chatEmpty;

  /// No description provided for @chatErrorNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось связаться с сервером'**
  String get chatErrorNetwork;

  /// No description provided for @chatErrorServer.
  ///
  /// In ru, this message translates to:
  /// **'Сервис временно недоступен'**
  String get chatErrorServer;

  /// No description provided for @chatErrorAuth.
  ///
  /// In ru, this message translates to:
  /// **'Сессия истекла. Войдите снова.'**
  String get chatErrorAuth;

  /// No description provided for @messageStatusSending.
  ///
  /// In ru, this message translates to:
  /// **'Отправляется'**
  String get messageStatusSending;

  /// No description provided for @messageStatusSent.
  ///
  /// In ru, this message translates to:
  /// **'Отправлено'**
  String get messageStatusSent;

  /// No description provided for @messageStatusFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось подтвердить отправку'**
  String get messageStatusFailed;

  /// No description provided for @messageStatusFailedSafe.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось отправить'**
  String get messageStatusFailedSafe;

  /// No description provided for @messageRetry.
  ///
  /// In ru, this message translates to:
  /// **'Повторить'**
  String get messageRetry;

  /// No description provided for @messageRetryConfirmTitle.
  ///
  /// In ru, this message translates to:
  /// **'Повторить отправку?'**
  String get messageRetryConfirmTitle;

  /// No description provided for @messageRetryConfirmText.
  ///
  /// In ru, this message translates to:
  /// **'Сервер мог принять сообщение, а ответ не дошёл. Повторная отправка может создать дубликат.'**
  String get messageRetryConfirmText;

  /// No description provided for @messageRetryConfirmYes.
  ///
  /// In ru, this message translates to:
  /// **'Отправить ещё раз'**
  String get messageRetryConfirmYes;

  /// No description provided for @messageRetryConfirmNo.
  ///
  /// In ru, this message translates to:
  /// **'Отмена'**
  String get messageRetryConfirmNo;

  /// No description provided for @messageToEditor.
  ///
  /// In ru, this message translates to:
  /// **'Вернуть в редактор'**
  String get messageToEditor;

  /// No description provided for @messageImageOpen.
  ///
  /// In ru, this message translates to:
  /// **'Открыть изображение'**
  String get messageImageOpen;

  /// No description provided for @messageImageLoadError.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось загрузить изображение'**
  String get messageImageLoadError;

  /// No description provided for @messageImageRetry.
  ///
  /// In ru, this message translates to:
  /// **'Повторить'**
  String get messageImageRetry;

  /// No description provided for @imageClose.
  ///
  /// In ru, this message translates to:
  /// **'Закрыть'**
  String get imageClose;

  /// No description provided for @imageErrorServer.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось загрузить изображение: сервис недоступен'**
  String get imageErrorServer;

  /// No description provided for @refreshErrorKeptOld.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось обновить: показаны ранее загруженные данные'**
  String get refreshErrorKeptOld;

  /// No description provided for @refreshErrorKeptOldServer.
  ///
  /// In ru, this message translates to:
  /// **'Сервис недоступен: показаны ранее загруженные данные'**
  String get refreshErrorKeptOldServer;

  /// No description provided for @connectionLost.
  ///
  /// In ru, this message translates to:
  /// **'Соединение с сервером потеряно, новые сообщения могут не появиться. Потяните, чтобы обновить.'**
  String get connectionLost;

  /// No description provided for @chatNotCached.
  ///
  /// In ru, this message translates to:
  /// **'Этот чат ещё не загружен'**
  String get chatNotCached;

  /// No description provided for @chatNotCachedHint.
  ///
  /// In ru, this message translates to:
  /// **'Нет соединения с сервером. Откройте этот чат при наличии интернета, чтобы загрузить переписку.'**
  String get chatNotCachedHint;

  /// No description provided for @chatOfflineCached.
  ///
  /// In ru, this message translates to:
  /// **'Нет соединения: показаны сохранённые сообщения'**
  String get chatOfflineCached;

  /// No description provided for @chatNewMessages.
  ///
  /// In ru, this message translates to:
  /// **'Новые сообщения'**
  String get chatNewMessages;

  /// No description provided for @chatMute.
  ///
  /// In ru, this message translates to:
  /// **'Отключить уведомления канала'**
  String get chatMute;

  /// No description provided for @chatUnmute.
  ///
  /// In ru, this message translates to:
  /// **'Включить уведомления канала'**
  String get chatUnmute;

  /// No description provided for @chatMutedBanner.
  ///
  /// In ru, this message translates to:
  /// **'Уведомления этого канала отключены'**
  String get chatMutedBanner;

  /// No description provided for @messageStatusQueued.
  ///
  /// In ru, this message translates to:
  /// **'В очереди'**
  String get messageStatusQueued;

  /// No description provided for @messageEdit.
  ///
  /// In ru, this message translates to:
  /// **'Изменить'**
  String get messageEdit;

  /// No description provided for @messageCancel.
  ///
  /// In ru, this message translates to:
  /// **'Отменить'**
  String get messageCancel;

  /// No description provided for @messageRemoveFromQueue.
  ///
  /// In ru, this message translates to:
  /// **'Убрать из очереди'**
  String get messageRemoveFromQueue;

  /// No description provided for @messageEditTitle.
  ///
  /// In ru, this message translates to:
  /// **'Изменить сообщение'**
  String get messageEditTitle;

  /// No description provided for @messageEditConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить'**
  String get messageEditConfirm;

  /// No description provided for @messageEditCancel.
  ///
  /// In ru, this message translates to:
  /// **'Отмена'**
  String get messageEditCancel;

  /// No description provided for @notificationTitle.
  ///
  /// In ru, this message translates to:
  /// **'Новое в {chat}'**
  String notificationTitle(String chat);

  /// No description provided for @notificationNewMessages.
  ///
  /// In ru, this message translates to:
  /// **'Новых сообщений: {count}'**
  String notificationNewMessages(int count);

  /// No description provided for @notificationsDisabled.
  ///
  /// In ru, this message translates to:
  /// **'Уведомления отключены: счётчики непрочитанного продолжают работать'**
  String get notificationsDisabled;

  /// No description provided for @imageNeedsNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Для загрузки изображения нужен интернет'**
  String get imageNeedsNetwork;

  /// No description provided for @unreadBadgeSemantics.
  ///
  /// In ru, this message translates to:
  /// **'Непрочитанных: {count}'**
  String unreadBadgeSemantics(int count);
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
