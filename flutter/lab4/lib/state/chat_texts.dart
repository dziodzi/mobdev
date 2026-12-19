import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';

/// Строки для уведомлений и фоновых операций (без BuildContext).
///
/// Использует сгенерированный [AppLocalizations] для русской локали —
/// все пользовательские строки по-прежнему в ARB.
class ChatTexts {
  ChatTexts(this._l10n);

  final AppLocalizations _l10n;

  static Future<ChatTexts> load() async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ru'));
    return ChatTexts(l10n);
  }

  String newMessagesTitle(String chat) => _l10n.notificationTitle(chat);

  String newMessagesBody(int count) => _l10n.notificationNewMessages(count);
}
