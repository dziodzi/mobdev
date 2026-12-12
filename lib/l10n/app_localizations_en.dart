// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Channels';

  @override
  String get loginTitle => 'Sign in';

  @override
  String get loginLabel => 'Login';

  @override
  String get passwordLabel => 'Password';

  @override
  String get signIn => 'Sign in';

  @override
  String get invalidCredentials => 'Wrong login or password';

  @override
  String get offline => 'Could not reach the server';

  @override
  String get serverUnavailable => 'The service is temporarily unavailable';

  @override
  String get channelsTitle => 'Channels';

  @override
  String get selectChat => 'Select a chat';

  @override
  String get emptyChannels => 'No channels yet';

  @override
  String get emptyMessages => 'No messages yet';

  @override
  String get retry => 'Retry';

  @override
  String get logout => 'Log out';

  @override
  String get backToChats => 'Back to chats';

  @override
  String get refresh => 'Refresh';

  @override
  String get messageHint => 'Message';

  @override
  String get send => 'Send';

  @override
  String get sending => 'Sending';

  @override
  String get sent => 'Sent';

  @override
  String get unconfirmed => 'Could not confirm delivery';

  @override
  String get sendFailedOffline =>
      'Could not reach the server. The message may have been delivered.';

  @override
  String get sendFailedServer =>
      'The service is temporarily unavailable. The message may have been delivered.';

  @override
  String get retrySendTitle => 'Send again?';

  @override
  String get retrySendWarning => 'The message may already have been delivered.';

  @override
  String get cancel => 'Cancel';

  @override
  String get returnToEditor => 'Return to editor';

  @override
  String get retrySend => 'Send again';

  @override
  String get imageLoadFailed => 'Could not load the image';

  @override
  String get closeImage => 'Close image';

  @override
  String get openImage => 'Open image';

  @override
  String get loading => 'Loading';

  @override
  String get queued => 'Queued';

  @override
  String get chatNotCached => 'This chat has not been loaded yet';

  @override
  String get newMessages => 'New messages';

  @override
  String get muteNotifications => 'Mute notifications';

  @override
  String get unmuteNotifications => 'Unmute notifications';

  @override
  String get imageNeedsNetwork =>
      'Internet is required to load the full-size image';

  @override
  String get showingCached => 'Showing saved data';

  @override
  String notificationBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: '$count new message',
    );
    return '$_temp0';
  }

  @override
  String get editQueued => 'Edit';

  @override
  String get cancelQueued => 'Remove from queue';

  @override
  String get removeUnconfirmed => 'Remove from queue';
}
