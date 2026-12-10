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
  String get login => 'Войти';

  @override
  String get username => 'Логин';

  @override
  String get password => 'Пароль';

  @override
  String get loginHint =>
      'Зарегистрироваться можно на faerytea.name/adduser.html';

  @override
  String get invalidCredentials => 'Неверный логин или пароль';

  @override
  String get networkError => 'Не удалось связаться с сервером';

  @override
  String get serverError => 'Сервис временно недоступен';

  @override
  String get retry => 'Повторить';

  @override
  String get channels => 'Каналы';

  @override
  String get chooseChannel => 'Выберите чат';

  @override
  String get emptyChannels => 'Каналов пока нет';

  @override
  String get emptyMessages => 'Сообщений пока нет';

  @override
  String get loadOlder => 'Загрузить предыдущие';

  @override
  String get refresh => 'Обновить';

  @override
  String get logout => 'Выйти';

  @override
  String get message => 'Сообщение';

  @override
  String get send => 'Отправить';

  @override
  String get sending => 'Отправляется';

  @override
  String get sent => 'Отправлено';

  @override
  String get unconfirmed => 'Не удалось подтвердить отправку';

  @override
  String get restoreDraft => 'Вернуть в редактор';

  @override
  String get retrySend => 'Отправить повторно';

  @override
  String get uncertainTitle => 'Возможна повторная доставка';

  @override
  String get uncertainBody =>
      'Сервер мог получить сообщение, даже если ответ потерялся. Повторить отправку вручную?';

  @override
  String get cancel => 'Отмена';

  @override
  String get close => 'Закрыть';

  @override
  String get imageError => 'Не удалось загрузить изображение';

  @override
  String get sessionExpired => 'Сеанс завершён. Войдите снова.';

  @override
  String get loading => 'Загрузка';

  @override
  String get channelsError => 'Не удалось загрузить каналы';

  @override
  String get messagesError => 'Не удалось загрузить сообщения';

  @override
  String get olderError => 'Не удалось загрузить предыдущие сообщения';

  @override
  String get refreshHint => 'Потяните вниз для обновления';

  @override
  String get back => 'Назад';

  @override
  String get openImage => 'Открыть изображение';
}
