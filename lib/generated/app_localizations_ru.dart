// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Контакты';

  @override
  String get searchHint => 'Поиск по имени';

  @override
  String get sortAscending => 'А → Я';

  @override
  String get sortDescending => 'Я → А';

  @override
  String foundCount(int count) {
    return 'Найдено: $count';
  }

  @override
  String get loading => 'Загрузка контактов…';

  @override
  String get permissionTitle => 'Нужен доступ к контактам';

  @override
  String get permissionDescription =>
      'Разрешите чтение контактов, чтобы увидеть адресную книгу.';

  @override
  String get permissionDenied => 'Доступ к контактам не предоставлен.';

  @override
  String get requestPermission => 'Запросить доступ';

  @override
  String get openSettings => 'Открыть настройки';

  @override
  String get emptyContacts => 'В адресной книге пока нет контактов.';

  @override
  String get emptySearch => 'По вашему запросу ничего не найдено.';

  @override
  String get readError => 'Не удалось прочитать контакты.';

  @override
  String get retry => 'Повторить';

  @override
  String get refresh => 'Обновить';

  @override
  String get noName => 'Без имени';

  @override
  String get noPhone => 'Номер телефона не указан';

  @override
  String get hasEmail => 'Есть email';

  @override
  String get detailsTitle => 'Контакт';

  @override
  String get phones => 'Телефоны';

  @override
  String get emails => 'Email';

  @override
  String get moreInformation => 'Дополнительная информация';

  @override
  String get organization => 'Организация';

  @override
  String get department => 'Отдел';

  @override
  String get jobTitle => 'Должность';

  @override
  String get address => 'Адрес';

  @override
  String get birthday => 'День рождения';

  @override
  String get note => 'Заметка';

  @override
  String get website => 'Сайт';
}
