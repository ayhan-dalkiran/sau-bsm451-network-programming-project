import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_tr.dart';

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
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('tr'),
  ];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'SecureChat'**
  String get appName;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @createAccount.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get createAccount;

  /// No description provided for @switchToSignIn.
  ///
  /// In en, this message translates to:
  /// **'I already have an account'**
  String get switchToSignIn;

  /// No description provided for @switchToRegister.
  ///
  /// In en, this message translates to:
  /// **'Create a new account'**
  String get switchToRegister;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @usernameRule.
  ///
  /// In en, this message translates to:
  /// **'3-32 characters: a-z, 0-9, _ . -'**
  String get usernameRule;

  /// No description provided for @passwordRule.
  ///
  /// In en, this message translates to:
  /// **'At least 8 characters'**
  String get passwordRule;

  /// No description provided for @generatingKeys.
  ///
  /// In en, this message translates to:
  /// **'Generating your encryption keys. This can take a few seconds.'**
  String get generatingKeys;

  /// No description provided for @serverSettings.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get serverSettings;

  /// No description provided for @serverAddress.
  ///
  /// In en, this message translates to:
  /// **'Server address'**
  String get serverAddress;

  /// No description provided for @port.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get port;

  /// No description provided for @caCertificate.
  ///
  /// In en, this message translates to:
  /// **'CA certificate'**
  String get caCertificate;

  /// No description provided for @caCertificateHelp.
  ///
  /// In en, this message translates to:
  /// **'Paste the contents of the server\'s ca.crt, or import a file above.'**
  String get caCertificateHelp;

  /// No description provided for @importFromFile.
  ///
  /// In en, this message translates to:
  /// **'Import from file'**
  String get importFromFile;

  /// No description provided for @importFromFileHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose the server\'s securechat-server.json to fill in everything at once. A ca.crt fills in only the certificate.'**
  String get importFromFileHelp;

  /// No description provided for @configImported.
  ///
  /// In en, this message translates to:
  /// **'Server details filled in from the file. Tap Save to keep them.'**
  String get configImported;

  /// No description provided for @errConfigFile.
  ///
  /// In en, this message translates to:
  /// **'This server file could not be used. Get a new securechat-server.json from the server.'**
  String get errConfigFile;

  /// No description provided for @errCaFile.
  ///
  /// In en, this message translates to:
  /// **'No certificate was found. Choose the server\'s securechat-server.json or ca.crt.'**
  String get errCaFile;

  /// No description provided for @rememberMe.
  ///
  /// In en, this message translates to:
  /// **'Remember me for 30 days'**
  String get rememberMe;

  /// No description provided for @jumpToLatest.
  ///
  /// In en, this message translates to:
  /// **'Latest messages'**
  String get jumpToLatest;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @chats.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get chats;

  /// No description provided for @newChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get newChat;

  /// No description provided for @newGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get newGroup;

  /// No description provided for @broadcastTitle.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get broadcastTitle;

  /// No description provided for @broadcastSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Message to all online users'**
  String get broadcastSubtitle;

  /// No description provided for @typeMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get typeMessage;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get logout;

  /// No description provided for @connecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get connecting;

  /// No description provided for @reconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get reconnecting;

  /// No description provided for @online.
  ///
  /// In en, this message translates to:
  /// **'online'**
  String get online;

  /// No description provided for @membersCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 member} other{{count} members}}'**
  String membersCount(int count);

  /// No description provided for @you.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get you;

  /// No description provided for @noChats.
  ///
  /// In en, this message translates to:
  /// **'No chats yet. Tap the button to start one.'**
  String get noChats;

  /// No description provided for @startChat.
  ///
  /// In en, this message translates to:
  /// **'Start chat'**
  String get startChat;

  /// No description provided for @enterUsername.
  ///
  /// In en, this message translates to:
  /// **'Search or enter a username'**
  String get enterUsername;

  /// No description provided for @e2eNotice.
  ///
  /// In en, this message translates to:
  /// **'Messages are end-to-end encrypted. Not even the server can read them.'**
  String get e2eNotice;

  /// No description provided for @messageUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This message could not be verified or decrypted.'**
  String get messageUnreadable;

  /// No description provided for @sendFailedTap.
  ///
  /// In en, this message translates to:
  /// **'Not sent. Tap to retry.'**
  String get sendFailedTap;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @groupName.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get groupName;

  /// No description provided for @addMemberHint.
  ///
  /// In en, this message translates to:
  /// **'Search or add a member by username'**
  String get addMemberHint;

  /// No description provided for @groupNeedsMembers.
  ///
  /// In en, this message translates to:
  /// **'Add at least one member and a group name.'**
  String get groupNeedsMembers;

  /// No description provided for @members.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get members;

  /// No description provided for @loggedInElsewhere.
  ///
  /// In en, this message translates to:
  /// **'You logged in from another device, so this session was closed.'**
  String get loggedInElsewhere;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @servers.
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get servers;

  /// No description provided for @addServer.
  ///
  /// In en, this message translates to:
  /// **'Add server'**
  String get addServer;

  /// No description provided for @editServer.
  ///
  /// In en, this message translates to:
  /// **'Edit server'**
  String get editServer;

  /// No description provided for @serverName.
  ///
  /// In en, this message translates to:
  /// **'Name (optional)'**
  String get serverName;

  /// No description provided for @noServers.
  ///
  /// In en, this message translates to:
  /// **'Add the server you want to chat on. You can add more later and switch between them with the menu button at the top left.'**
  String get noServers;

  /// No description provided for @removeServer.
  ///
  /// In en, this message translates to:
  /// **'Remove server'**
  String get removeServer;

  /// No description provided for @removeServerConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}? You will be signed out of it.'**
  String removeServerConfirm(String name);

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @newDeviceTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in on this device?'**
  String get newDeviceTitle;

  /// No description provided for @newDeviceBody.
  ///
  /// In en, this message translates to:
  /// **'This creates new keys for {username} on this device and signs you out on your other device. Chat history is not moved: it stays on the other device.'**
  String newDeviceBody(String username);

  /// No description provided for @useThisDevice.
  ///
  /// In en, this message translates to:
  /// **'Sign in here'**
  String get useThisDevice;

  /// No description provided for @users.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get users;

  /// No description provided for @errDeviceReplaced.
  ///
  /// In en, this message translates to:
  /// **'This account is now used on another device.'**
  String get errDeviceReplaced;

  /// No description provided for @errAuthFailed.
  ///
  /// In en, this message translates to:
  /// **'Wrong username or password.'**
  String get errAuthFailed;

  /// No description provided for @errUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'This username is already taken.'**
  String get errUsernameTaken;

  /// No description provided for @errUserNotFound.
  ///
  /// In en, this message translates to:
  /// **'This user does not exist.'**
  String get errUserNotFound;

  /// No description provided for @errBadRequest.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the request. Check the username and password rules.'**
  String get errBadRequest;

  /// No description provided for @errInvalidCsr.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the certificate request.'**
  String get errInvalidCsr;

  /// No description provided for @errNotMember.
  ///
  /// In en, this message translates to:
  /// **'You are not a member of this group.'**
  String get errNotMember;

  /// No description provided for @errWrongPassword.
  ///
  /// In en, this message translates to:
  /// **'Wrong password for the key stored on this device.'**
  String get errWrongPassword;

  /// No description provided for @errNoIdentity.
  ///
  /// In en, this message translates to:
  /// **'This device has no key for this user.'**
  String get errNoIdentity;

  /// No description provided for @errCertificate.
  ///
  /// In en, this message translates to:
  /// **'A certificate could not be verified.'**
  String get errCertificate;

  /// No description provided for @errTls.
  ///
  /// In en, this message translates to:
  /// **'Could not verify the server certificate. Check the CA certificate in the server settings.'**
  String get errTls;

  /// No description provided for @errCaMissing.
  ///
  /// In en, this message translates to:
  /// **'No CA certificate. Paste ca.crt in the server settings.'**
  String get errCaMissing;

  /// No description provided for @errNetwork.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the server.'**
  String get errNetwork;

  /// No description provided for @errGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong.'**
  String get errGeneric;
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
      <String>['en', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'tr':
      return AppLocalizationsTr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
