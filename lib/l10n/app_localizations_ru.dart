// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Каналы';

  @override
  String get loginTitle => 'Вход';

  @override
  String get loginLabel => 'Логин';

  @override
  String get passwordLabel => 'Пароль';

  @override
  String get signIn => 'Войти';

  @override
  String get invalidCredentials => 'Неверный логин или пароль';

  @override
  String get offline => 'Не удалось связаться с сервером';

  @override
  String get serverUnavailable => 'Сервис временно недоступен';

  @override
  String get channelsTitle => 'Каналы';

  @override
  String get selectChat => 'Выберите чат';

  @override
  String get emptyChannels => 'Каналов пока нет';

  @override
  String get emptyMessages => 'Сообщений пока нет';

  @override
  String get retry => 'Повторить';

  @override
  String get logout => 'Выйти';

  @override
  String get backToChats => 'К списку чатов';

  @override
  String get refresh => 'Обновить';

  @override
  String get messageHint => 'Сообщение';

  @override
  String get send => 'Отправить';

  @override
  String get sending => 'Отправляется';

  @override
  String get sent => 'Отправлено';

  @override
  String get unconfirmed => 'Не удалось подтвердить отправку';

  @override
  String get sendFailedOffline =>
      'Не удалось связаться с сервером. Сообщение могло быть доставлено.';

  @override
  String get sendFailedServer =>
      'Сервис временно недоступен. Сообщение могло быть доставлено.';

  @override
  String get retrySendTitle => 'Повторить отправку?';

  @override
  String get retrySendWarning => 'Сообщение могло быть доставлено серверу.';

  @override
  String get cancel => 'Отмена';

  @override
  String get returnToEditor => 'Вернуть в редактор';

  @override
  String get retrySend => 'Повторить';

  @override
  String get imageLoadFailed => 'Не удалось загрузить изображение';

  @override
  String get closeImage => 'Закрыть изображение';

  @override
  String get openImage => 'Открыть изображение';

  @override
  String get loading => 'Загрузка';

  @override
  String get queued => 'В очереди';

  @override
  String get chatNotCached => 'Этот чат ещё не загружен';

  @override
  String get newMessages => 'Новые сообщения';

  @override
  String get muteNotifications => 'Без уведомлений';

  @override
  String get unmuteNotifications => 'Включить уведомления';

  @override
  String get imageNeedsNetwork =>
      'Для загрузки полноразмерной картинки нужен интернет';

  @override
  String get showingCached => 'Показаны сохранённые данные';

  @override
  String notificationBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count новых сообщений',
      many: '$count новых сообщений',
      few: '$count новых сообщения',
      one: '$count новое сообщение',
    );
    return '$_temp0';
  }

  @override
  String get editQueued => 'Изменить';

  @override
  String get cancelQueued => 'Убрать из очереди';

  @override
  String get removeUnconfirmed => 'Убрать из очереди';
}
