import '../domain/chat_exception.dart';
import '../../l10n/app_localizations.dart';

String chatErrorText(AppLocalizations l10n, ChatErrorKind kind) {
  return switch (kind) {
    ChatErrorKind.credentials => l10n.invalidCredentials,
    ChatErrorKind.offline => l10n.offline,
    ChatErrorKind.server => l10n.serverUnavailable,
    ChatErrorKind.unauthorized => l10n.offline,
  };
}
