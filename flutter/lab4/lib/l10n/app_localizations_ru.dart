// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Чаты';

  @override
  String get loginTitle => 'Вход';

  @override
  String get loginUsernameLabel => 'Логин';

  @override
  String get loginPasswordLabel => 'Пароль';

  @override
  String get loginSubmit => 'Войти';

  @override
  String get loginHidePassword => 'Скрыть пароль';

  @override
  String get loginShowPassword => 'Показать пароль';

  @override
  String get loginErrorInvalid => 'Неверный логин или пароль';

  @override
  String get loginErrorNetwork => 'Не удалось связаться с сервером';

  @override
  String get loginErrorServer => 'Сервис временно недоступен';

  @override
  String get loginErrorEmpty => 'Введите логин и пароль';

  @override
  String get sessionExpired => 'Сессия истекла. Войдите снова.';

  @override
  String get chatsTitle => 'Чаты';

  @override
  String get chatsEmpty => 'Каналов пока нет';

  @override
  String get chatsErrorNetwork => 'Не удалось связаться с сервером';

  @override
  String get chatsErrorServer => 'Сервис временно недоступен';

  @override
  String get chatsErrorAuth => 'Сессия истекла. Войдите снова.';

  @override
  String get chatsRetry => 'Повторить';

  @override
  String get chatsRefresh => 'Обновить список каналов';

  @override
  String get chatCreate => 'Создать чат';

  @override
  String get chatCreateTitle => 'Новый чат';

  @override
  String get chatCreateHint => 'Название канала, например my_chat';

  @override
  String get chatCreateHelper => 'Канал получит имя <название>@channel';

  @override
  String get chatCreateInvalid =>
      'Недопустимое название: буквы, цифры, _ и -, без пробелов';

  @override
  String get chatCreateExists => 'Такой чат уже есть';

  @override
  String get chatCreateNetwork => 'Не удалось связаться с сервером';

  @override
  String get chatCreateServer => 'Сервис временно недоступен';

  @override
  String get chatCreateCancel => 'Отмена';

  @override
  String get chatCreateConfirm => 'Создать';

  @override
  String get logout => 'Выйти';

  @override
  String get logoutConfirmTitle => 'Выйти из аккаунта?';

  @override
  String get logoutConfirmText =>
      'Сохранённые данные входа, переписка, очередь исходящих, черновики и уведомления будут удалены с устройства.';

  @override
  String get logoutConfirmYes => 'Выйти';

  @override
  String get logoutConfirmNo => 'Отмена';

  @override
  String get selectChat => 'Выберите чат';

  @override
  String get chatBack => 'К списку чатов';

  @override
  String get chatRefresh => 'Обновить сообщения';

  @override
  String get chatMessageHint => 'Сообщение';

  @override
  String get chatSend => 'Отправить';

  @override
  String get chatLoadOlder => 'Загрузить ещё';

  @override
  String get chatLoadingOlder => 'Загрузка…';

  @override
  String get chatOlderErrorNetwork =>
      'Не удалось загрузить предыдущие сообщения: нет связи с сервером';

  @override
  String get chatOlderErrorServer =>
      'Не удалось загрузить предыдущие сообщения: сервис недоступен';

  @override
  String get chatOlderErrorAuth => 'Сессия истекла. Войдите снова.';

  @override
  String get chatBeginning => 'Начало истории';

  @override
  String get chatEmpty => 'В канале пока нет сообщений';

  @override
  String get chatErrorNetwork => 'Не удалось связаться с сервером';

  @override
  String get chatErrorServer => 'Сервис временно недоступен';

  @override
  String get chatErrorAuth => 'Сессия истекла. Войдите снова.';

  @override
  String get messageStatusSending => 'Отправляется';

  @override
  String get messageStatusSent => 'Отправлено';

  @override
  String get messageStatusFailed => 'Не удалось подтвердить отправку';

  @override
  String get messageStatusFailedSafe => 'Не удалось отправить';

  @override
  String get messageRetry => 'Повторить';

  @override
  String get messageRetryConfirmTitle => 'Повторить отправку?';

  @override
  String get messageRetryConfirmText =>
      'Сервер мог принять сообщение, а ответ не дошёл. Повторная отправка может создать дубликат.';

  @override
  String get messageRetryConfirmYes => 'Отправить ещё раз';

  @override
  String get messageRetryConfirmNo => 'Отмена';

  @override
  String get messageToEditor => 'Вернуть в редактор';

  @override
  String get messageImageOpen => 'Открыть изображение';

  @override
  String get messageImageLoadError => 'Не удалось загрузить изображение';

  @override
  String get messageImageRetry => 'Повторить';

  @override
  String get imageClose => 'Закрыть';

  @override
  String get imageErrorServer =>
      'Не удалось загрузить изображение: сервис недоступен';

  @override
  String get refreshErrorKeptOld =>
      'Не удалось обновить: показаны ранее загруженные данные';

  @override
  String get refreshErrorKeptOldServer =>
      'Сервис недоступен: показаны ранее загруженные данные';

  @override
  String get connectionLost =>
      'Соединение с сервером потеряно, новые сообщения могут не появиться. Потяните, чтобы обновить.';

  @override
  String get chatNotCached => 'Этот чат ещё не загружен';

  @override
  String get chatNotCachedHint =>
      'Нет соединения с сервером. Откройте этот чат при наличии интернета, чтобы загрузить переписку.';

  @override
  String get chatOfflineCached =>
      'Нет соединения: показаны сохранённые сообщения';

  @override
  String get chatNewMessages => 'Новые сообщения';

  @override
  String get chatMute => 'Отключить уведомления канала';

  @override
  String get chatUnmute => 'Включить уведомления канала';

  @override
  String get chatMutedBanner => 'Уведомления этого канала отключены';

  @override
  String get messageStatusQueued => 'В очереди';

  @override
  String get messageEdit => 'Изменить';

  @override
  String get messageCancel => 'Отменить';

  @override
  String get messageRemoveFromQueue => 'Убрать из очереди';

  @override
  String get messageEditTitle => 'Изменить сообщение';

  @override
  String get messageEditConfirm => 'Сохранить';

  @override
  String get messageEditCancel => 'Отмена';

  @override
  String notificationTitle(String chat) {
    return 'Новое в $chat';
  }

  @override
  String notificationNewMessages(int count) {
    return 'Новых сообщений: $count';
  }

  @override
  String get notificationsDisabled =>
      'Уведомления отключены: счётчики непрочитанного продолжают работать';

  @override
  String get imageNeedsNetwork => 'Для загрузки изображения нужен интернет';

  @override
  String unreadBadgeSemantics(int count) {
    return 'Непрочитанных: $count';
  }
}
