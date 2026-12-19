// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get live => 'Вход на faerytea.name';

  @override
  String get app => 'Каналы';

  @override
  String get intro => 'Войдите, чтобы продолжить общение';

  @override
  String get user => 'Логин';

  @override
  String get password => 'Пароль';

  @override
  String get login => 'Войти';

  @override
  String get logout => 'Выйти';

  @override
  String get bad => 'Неверный логин или пароль';

  @override
  String get offline => 'Не удалось связаться с сервером';

  @override
  String get server => 'Сервис временно недоступен';

  @override
  String get storage => 'Не удалось сохранить данные на устройстве';

  @override
  String get expired => 'Сессия истекла. Войдите снова';

  @override
  String get empty => 'Каналов пока нет';

  @override
  String get pick => 'Выберите чат';

  @override
  String get none => 'Сообщений пока нет';

  @override
  String get retry => 'Повторить';

  @override
  String get refresh => 'Обновить';

  @override
  String get older => 'Ранние сообщения';

  @override
  String get message => 'Сообщение';

  @override
  String get send => 'Отправить';

  @override
  String get sent => 'Отправлено';

  @override
  String get sending => 'Отправляется';

  @override
  String get failed => 'Не удалось подтвердить отправку';

  @override
  String get edit => 'Вернуть в редактор';

  @override
  String get warn =>
      'Сообщение могло быть доставлено. Повторная отправка может создать копию.';

  @override
  String get cancel => 'Отмена';

  @override
  String get photo => 'Открыть изображение';

  @override
  String get close => 'Закрыть';

  @override
  String get draft => 'Черновик';

  @override
  String get back => 'К каналам';

  @override
  String get demo => 'Деморежим';

  @override
  String get network => 'Сеть';

  @override
  String get expire => 'Завершить сессию на сервере';

  @override
  String get lost => 'Потерять ответ при отправке';

  @override
  String get cached => 'Сохранённые данные';

  @override
  String get notLoaded => 'Этот чат ещё не загружен';

  @override
  String get needNetwork => 'Для загрузки изображения нужен интернет';

  @override
  String get newMessages => 'Новые сообщения';

  @override
  String inbound(Object count) {
    return 'Новые сообщения · $count';
  }

  @override
  String get queued => 'В очереди';

  @override
  String get change => 'Изменить';

  @override
  String get remove => 'Убрать из очереди';

  @override
  String get save => 'Сохранить';

  @override
  String get enable => 'Включить уведомления';

  @override
  String get disable => 'Отключить уведомления';

  @override
  String get muted => 'Без звука';

  @override
  String get mute => 'Отключить уведомления канала';

  @override
  String get unmute => 'Включить уведомления канала';

  @override
  String get denied =>
      'Разрешите уведомления в настройках iPhone. Счётчики продолжают работать.';

  @override
  String get simulate => 'Два сообщения в «Дизайн»';

  @override
  String get another => 'Два сообщения в «Книги»';

  @override
  String get check => 'Проверить обновления';

  @override
  String get incomingText => 'Есть новая версия макета';

  @override
  String get incomingQuestion => 'Посмотришь сегодня?';

  @override
  String get unknownHelp =>
      'Проверьте историю. Удаление из очереди не удаляет сообщение с сервера.';

  @override
  String get offlineMode => 'Сеть отключена';

  @override
  String get notifyError => 'Не удалось показать уведомление';

  @override
  String get editQueued => 'Изменить сообщение';

  @override
  String get waiting => 'Сначала проверьте отправку предыдущего сообщения';

  @override
  String get refreshing => 'Обновление…';
}
