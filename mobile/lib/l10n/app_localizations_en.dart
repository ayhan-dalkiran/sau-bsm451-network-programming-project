// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'SecureChat';

  @override
  String get signIn => 'Sign in';

  @override
  String get createAccount => 'Create account';

  @override
  String get switchToSignIn => 'I already have an account';

  @override
  String get switchToRegister => 'Create a new account';

  @override
  String get username => 'Username';

  @override
  String get password => 'Password';

  @override
  String get usernameRule => '3-32 characters: a-z, 0-9, _ . -';

  @override
  String get passwordRule => 'At least 8 characters';

  @override
  String get generatingKeys =>
      'Generating your encryption keys. This can take a few seconds.';

  @override
  String get serverSettings => 'Server';

  @override
  String get serverAddress => 'Server address';

  @override
  String get port => 'Port';

  @override
  String get caCertificate => 'CA certificate';

  @override
  String get caCertificateHelp =>
      'Choose the ca.crt of the server you connect to, or paste its contents. A text or Markdown file that contains the certificate works too.';

  @override
  String get caFromFile => 'Choose a file';

  @override
  String get errCaFile =>
      'No certificate was found. Choose the server\'s ca.crt or a file that contains it.';

  @override
  String get rememberMe => 'Remember me for 30 days';

  @override
  String get jumpToLatest => 'Latest messages';

  @override
  String get save => 'Save';

  @override
  String get chats => 'Chats';

  @override
  String get newChat => 'New chat';

  @override
  String get newGroup => 'New group';

  @override
  String get broadcastTitle => 'Everyone';

  @override
  String get broadcastSubtitle => 'Message to all online users';

  @override
  String get typeMessage => 'Message';

  @override
  String get settings => 'Settings';

  @override
  String get theme => 'Theme';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get language => 'Language';

  @override
  String get languageSystem => 'System';

  @override
  String get logout => 'Log out';

  @override
  String get connecting => 'Connecting…';

  @override
  String get reconnecting => 'Reconnecting…';

  @override
  String get online => 'online';

  @override
  String membersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count members',
      one: '1 member',
    );
    return '$_temp0';
  }

  @override
  String get you => 'You';

  @override
  String get noChats => 'No chats yet. Tap the button to start one.';

  @override
  String get startChat => 'Start chat';

  @override
  String get enterUsername => 'Enter a username';

  @override
  String get onlineNow => 'Online now';

  @override
  String get e2eNotice =>
      'Messages are end-to-end encrypted. Not even the server can read them.';

  @override
  String get messageUnreadable =>
      'This message could not be verified or decrypted.';

  @override
  String get sendFailedTap => 'Not sent. Tap to retry.';

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get groupName => 'Group name';

  @override
  String get addMemberHint => 'Add a member by username';

  @override
  String get groupNeedsMembers => 'Add at least one member and a group name.';

  @override
  String get members => 'Members';

  @override
  String get loggedInElsewhere =>
      'You logged in from another device, so this session was closed.';

  @override
  String get ok => 'OK';

  @override
  String get errAuthFailed => 'Wrong username or password.';

  @override
  String get errUsernameTaken => 'This username is already taken.';

  @override
  String get errUserNotFound => 'This user does not exist.';

  @override
  String get errBadRequest =>
      'The server rejected the request. Check the username and password rules.';

  @override
  String get errInvalidCsr => 'The server rejected the certificate request.';

  @override
  String get errNotMember => 'You are not a member of this group.';

  @override
  String get errWrongPassword =>
      'Wrong password for the key stored on this device.';

  @override
  String get errNoIdentity =>
      'This device has no key for this user. Sign in on the device where you registered.';

  @override
  String get errCertificate => 'A certificate could not be verified.';

  @override
  String get errTls =>
      'Could not verify the server certificate. Check the CA certificate in the server settings.';

  @override
  String get errCaMissing =>
      'No CA certificate. Paste ca.crt in the server settings.';

  @override
  String get errNetwork => 'Could not reach the server.';

  @override
  String get errGeneric => 'Something went wrong.';
}
