import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_nl.dart';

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

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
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
    Locale('nl')
  ];

  /// No description provided for @loginWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome home.'**
  String get loginWelcomeTitle;

  /// No description provided for @loginSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to take control of the ambience.'**
  String get loginSubtitle;

  /// No description provided for @loginUserLabel.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get loginUserLabel;

  /// No description provided for @loginPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get loginPasswordLabel;

  /// No description provided for @loginAction.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get loginAction;

  /// No description provided for @loginErrorBadCredentials.
  ///
  /// In en, this message translates to:
  /// **'Incorrect username or password'**
  String get loginErrorBadCredentials;

  /// No description provided for @loginErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach the server. Start the backend (port 4000) and try again.'**
  String get loginErrorNetwork;

  /// No description provided for @loginOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get loginOpen;

  /// No description provided for @installerLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Installer configuration'**
  String get installerLoginTitle;

  /// No description provided for @installerLoginDescription.
  ///
  /// In en, this message translates to:
  /// **'Sign in with an administrator account to edit the house, devices, and KNX.'**
  String get installerLoginDescription;

  /// No description provided for @installerLoginAdminOnlyError.
  ///
  /// In en, this message translates to:
  /// **'Only administrator accounts can sign in to the installer app.'**
  String get installerLoginAdminOnlyError;

  /// No description provided for @actionBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// No description provided for @actionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get actionSave;

  /// No description provided for @actionDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get actionDone;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// No description provided for @actionOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get actionOpen;

  /// No description provided for @actionClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// No description provided for @actionSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get actionSignOut;

  /// No description provided for @actionContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get actionContinue;

  /// No description provided for @actionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get actionRefresh;

  /// No description provided for @actionUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get actionUpdate;

  /// No description provided for @actionInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get actionInstall;

  /// No description provided for @actionDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get actionDisconnect;

  /// No description provided for @actionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get actionEdit;

  /// No description provided for @actionAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get actionAdd;

  /// No description provided for @actionStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get actionStart;

  /// No description provided for @actionStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get actionStop;

  /// No description provided for @actionYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get actionYes;

  /// No description provided for @actionNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get actionNo;

  /// No description provided for @actionReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get actionReady;

  /// No description provided for @actionSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get actionSend;

  /// No description provided for @commonOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get commonOn;

  /// No description provided for @commonOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get commonOff;

  /// No description provided for @commonOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get commonOffline;

  /// No description provided for @mediaStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get mediaStopped;

  /// No description provided for @mediaPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get mediaPaused;

  /// No description provided for @mediaStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get mediaStarting;

  /// No description provided for @colorTemperature.
  ///
  /// In en, this message translates to:
  /// **'Color temperature'**
  String get colorTemperature;

  /// No description provided for @commonAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get commonAuto;

  /// No description provided for @commonNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get commonNone;

  /// No description provided for @commonUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get commonUnknown;

  /// No description provided for @commonError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get commonError;

  /// No description provided for @commonLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get commonLoading;

  /// No description provided for @commonFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed: {error}'**
  String commonFailed(String error);

  /// No description provided for @commonSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Save failed: {error}'**
  String commonSaveFailed(String error);

  /// No description provided for @commonLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load: {error}'**
  String commonLoadFailed(String error);

  /// No description provided for @greetingNight.
  ///
  /// In en, this message translates to:
  /// **'Good night'**
  String get greetingNight;

  /// No description provided for @greetingMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get greetingMorning;

  /// No description provided for @greetingAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get greetingAfternoon;

  /// No description provided for @greetingEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get greetingEvening;

  /// No description provided for @dashRooms.
  ///
  /// In en, this message translates to:
  /// **'ROOMS'**
  String get dashRooms;

  /// No description provided for @dashScenes.
  ///
  /// In en, this message translates to:
  /// **'SCENES'**
  String get dashScenes;

  /// No description provided for @dashSystems.
  ///
  /// In en, this message translates to:
  /// **'SYSTEMS'**
  String get dashSystems;

  /// No description provided for @dashFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get dashFavorites;

  /// No description provided for @dashAlarm.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get dashAlarm;

  /// No description provided for @dashEnergy.
  ///
  /// In en, this message translates to:
  /// **'Energy'**
  String get dashEnergy;

  /// No description provided for @dashCharts.
  ///
  /// In en, this message translates to:
  /// **'Charts'**
  String get dashCharts;

  /// No description provided for @dashNoCharts.
  ///
  /// In en, this message translates to:
  /// **'No charts'**
  String get dashNoCharts;

  /// No description provided for @dashNoChartsYet.
  ///
  /// In en, this message translates to:
  /// **'No charts for this account yet.'**
  String get dashNoChartsYet;

  /// No description provided for @systemFavoritesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts and devices'**
  String get systemFavoritesSubtitle;

  /// No description provided for @systemNoFavoritesHint.
  ///
  /// In en, this message translates to:
  /// **'No favorites yet.\nStar a device or function group in a room.'**
  String get systemNoFavoritesHint;

  /// No description provided for @dashNoScenesInBuilding.
  ///
  /// In en, this message translates to:
  /// **'No scenes in this building'**
  String get dashNoScenesInBuilding;

  /// No description provided for @dashNoSystemsInBuilding.
  ///
  /// In en, this message translates to:
  /// **'No systems in this building'**
  String get dashNoSystemsInBuilding;

  /// No description provided for @dashNoDevices.
  ///
  /// In en, this message translates to:
  /// **'No devices.'**
  String get dashNoDevices;

  /// No description provided for @dashReorderBuildings.
  ///
  /// In en, this message translates to:
  /// **'Reorder buildings'**
  String get dashReorderBuildings;

  /// No description provided for @dashReorderFloors.
  ///
  /// In en, this message translates to:
  /// **'Reorder floors'**
  String get dashReorderFloors;

  /// No description provided for @dashReorderScenes.
  ///
  /// In en, this message translates to:
  /// **'Reorder scenes'**
  String get dashReorderScenes;

  /// No description provided for @dashReorderRooms.
  ///
  /// In en, this message translates to:
  /// **'Reorder rooms'**
  String get dashReorderRooms;

  /// No description provided for @dashManageSystems.
  ///
  /// In en, this message translates to:
  /// **'Manage systems'**
  String get dashManageSystems;

  /// No description provided for @dashSignOutConfirm.
  ///
  /// In en, this message translates to:
  /// **'Sign out on this panel?'**
  String get dashSignOutConfirm;

  /// No description provided for @dashNoServerConnection.
  ///
  /// In en, this message translates to:
  /// **'No connection to the server. Reconnecting…'**
  String get dashNoServerConnection;

  /// No description provided for @dashTechConfig.
  ///
  /// In en, this message translates to:
  /// **'Technical configuration'**
  String get dashTechConfig;

  /// No description provided for @dashLightingActive.
  ///
  /// In en, this message translates to:
  /// **'Lighting on'**
  String get dashLightingActive;

  /// No description provided for @dashHeaterActive.
  ///
  /// In en, this message translates to:
  /// **'Heater on'**
  String get dashHeaterActive;

  /// No description provided for @dashFireplaceActive.
  ///
  /// In en, this message translates to:
  /// **'Fireplace on'**
  String get dashFireplaceActive;

  /// No description provided for @dashAcActive.
  ///
  /// In en, this message translates to:
  /// **'Air conditioning on'**
  String get dashAcActive;

  /// No description provided for @dashMusicPlaying.
  ///
  /// In en, this message translates to:
  /// **'Music playing'**
  String get dashMusicPlaying;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @settingsHouses.
  ///
  /// In en, this message translates to:
  /// **'Homes'**
  String get settingsHouses;

  /// No description provided for @settingsHousesSubtitleSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch between servers'**
  String get settingsHousesSubtitleSwitch;

  /// No description provided for @settingsAppearanceMenuTitle.
  ///
  /// In en, this message translates to:
  /// **'Display'**
  String get settingsAppearanceMenuTitle;

  /// No description provided for @settingsAppearanceMenuSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Light, dark, or automatic · language'**
  String get settingsAppearanceMenuSubtitle;

  /// No description provided for @settingsAppearanceSection.
  ///
  /// In en, this message translates to:
  /// **'DISPLAY'**
  String get settingsAppearanceSection;

  /// No description provided for @settingsAppearanceInfo.
  ///
  /// In en, this message translates to:
  /// **'Choose light, dark, or automatic.\n\n{autoHint}'**
  String settingsAppearanceInfo(String autoHint);

  /// No description provided for @settingsAppearanceAutoHintOn.
  ///
  /// In en, this message translates to:
  /// **'Auto switches according to the light and dark times below.'**
  String get settingsAppearanceAutoHintOn;

  /// No description provided for @settingsAppearanceAutoHintOff.
  ///
  /// In en, this message translates to:
  /// **'Light or dark stays fixed until you choose Auto.'**
  String get settingsAppearanceAutoHintOff;

  /// No description provided for @settingsThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsThemeLight;

  /// No description provided for @settingsThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsThemeDark;

  /// No description provided for @settingsThemeAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get settingsThemeAuto;

  /// No description provided for @settingsLanguageTitle.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageTitle;

  /// No description provided for @settingsLanguageInfo.
  ///
  /// In en, this message translates to:
  /// **'Choose Dutch or English for Archie Home. System follows the device language when Dutch or English is available.'**
  String get settingsLanguageInfo;

  /// No description provided for @settingsLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsLanguageSystem;

  /// No description provided for @settingsLanguageDutch.
  ///
  /// In en, this message translates to:
  /// **'Dutch'**
  String get settingsLanguageDutch;

  /// No description provided for @settingsLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get settingsLanguageEnglish;

  /// No description provided for @settingsDoorbell.
  ///
  /// In en, this message translates to:
  /// **'Doorbell'**
  String get settingsDoorbell;

  /// No description provided for @settingsDoorbellSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Mute for this account'**
  String get settingsDoorbellSubtitle;

  /// No description provided for @settingsAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation'**
  String get settingsAutomation;

  /// No description provided for @settingsAutomationSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Schedules and optional logic'**
  String get settingsAutomationSubtitle;

  /// No description provided for @settingsDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get settingsDevices;

  /// No description provided for @settingsDevicesSubtitleStaff.
  ///
  /// In en, this message translates to:
  /// **'Your sessions · invite via Users'**
  String get settingsDevicesSubtitleStaff;

  /// No description provided for @settingsDevicesSubtitleUser.
  ///
  /// In en, this message translates to:
  /// **'Your linked screens'**
  String get settingsDevicesSubtitleUser;

  /// No description provided for @settingsScreenClean.
  ///
  /// In en, this message translates to:
  /// **'Clean screen'**
  String get settingsScreenClean;

  /// No description provided for @settingsScreenCleanSubtitle.
  ///
  /// In en, this message translates to:
  /// **'20 seconds with no touch response'**
  String get settingsScreenCleanSubtitle;

  /// No description provided for @settingsWallTablet.
  ///
  /// In en, this message translates to:
  /// **'Wall tablet'**
  String get settingsWallTablet;

  /// No description provided for @settingsWallTabletSubtitle.
  ///
  /// In en, this message translates to:
  /// **'This screen only'**
  String get settingsWallTabletSubtitle;

  /// No description provided for @settingsSpotify.
  ///
  /// In en, this message translates to:
  /// **'Spotify'**
  String get settingsSpotify;

  /// No description provided for @settingsSpotifySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Account for this home'**
  String get settingsSpotifySubtitle;

  /// No description provided for @settingsKnxScenes.
  ///
  /// In en, this message translates to:
  /// **'KNX scenes'**
  String get settingsKnxScenes;

  /// No description provided for @settingsKnxScenesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Adjust KNX scene values yourself'**
  String get settingsKnxScenesSubtitle;

  /// No description provided for @settingsUsers.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get settingsUsers;

  /// No description provided for @settingsUsersSubtitleInstaller.
  ///
  /// In en, this message translates to:
  /// **'Accounts, roles, and access'**
  String get settingsUsersSubtitleInstaller;

  /// No description provided for @settingsUsersSubtitleAdmin.
  ///
  /// In en, this message translates to:
  /// **'Accounts, access, block installer'**
  String get settingsUsersSubtitleAdmin;

  /// No description provided for @settingsSignedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as {user} · {role}'**
  String settingsSignedInAs(String user, String role);

  /// No description provided for @settingsSchedulesSection.
  ///
  /// In en, this message translates to:
  /// **'SCHEDULES'**
  String get settingsSchedulesSection;

  /// No description provided for @settingsSchedulesInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Schedules'**
  String get settingsSchedulesInfoTitle;

  /// No description provided for @settingsSchedulesInfoBody.
  ///
  /// In en, this message translates to:
  /// **'Run actions at a set time or by sunrise/sunset. Optional logic can combine conditions.'**
  String get settingsSchedulesInfoBody;

  /// No description provided for @settingsSchedulesLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load schedules: {error}'**
  String settingsSchedulesLoadFailed(String error);

  /// No description provided for @settingsScheduleStarted.
  ///
  /// In en, this message translates to:
  /// **'{name} started'**
  String settingsScheduleStarted(String name);

  /// No description provided for @settingsWallPanelSection.
  ///
  /// In en, this message translates to:
  /// **'WALL PANEL'**
  String get settingsWallPanelSection;

  /// No description provided for @settingsWallPanelSubtitle.
  ///
  /// In en, this message translates to:
  /// **'This screen in the device list'**
  String get settingsWallPanelSubtitle;

  /// No description provided for @settingsWallPanelInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Wall panel mode'**
  String get settingsWallPanelInfoTitle;

  /// No description provided for @settingsWallPanelInfoBody.
  ///
  /// In en, this message translates to:
  /// **'Turn this on for a wall-mounted tablet. The device is shown as a wall panel in the session list.\n\nInviting phones: only with owner or installer login. A regular user on this screen cannot do that.\n\nOnly the owner or installer may turn this off.'**
  String get settingsWallPanelInfoBody;

  /// No description provided for @settingsWallPanelToggle.
  ///
  /// In en, this message translates to:
  /// **'This is a wall panel'**
  String get settingsWallPanelToggle;

  /// No description provided for @settingsWallTabletSection.
  ///
  /// In en, this message translates to:
  /// **'WALL TABLET'**
  String get settingsWallTabletSection;

  /// No description provided for @settingsWallTabletInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Wall tablet'**
  String get settingsWallTabletInfoTitle;

  /// No description provided for @settingsWallTabletInfoBody.
  ///
  /// In en, this message translates to:
  /// **'These settings apply only to this device. On a phone or in the browser they do not affect the wall tablet.\n\nAfter inactivity this screen returns home, then a clock screensaver. In a bedroom you can enable standby: the screen turns off and the backlight goes out.\n\nLink the location where this tablet is mounted. Optionally the screensaver shows a room temperature. Outdoor temperature only if Technical configuration → KNX → Display on bus has an outdoor-temp GA.\n\nDisable the screensaver while that room’s music player is fullscreen.'**
  String get settingsWallTabletInfoBody;

  /// No description provided for @settingsWallTabletLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Wall tablet settings: {error}'**
  String settingsWallTabletLoadFailed(String error);

  /// No description provided for @settingsIdleScreensaver.
  ///
  /// In en, this message translates to:
  /// **'Idle & screensaver'**
  String get settingsIdleScreensaver;

  /// No description provided for @settingsNoScreensaverMedia.
  ///
  /// In en, this message translates to:
  /// **'No screensaver while media player is open'**
  String get settingsNoScreensaverMedia;

  /// No description provided for @settingsTabletLocation.
  ///
  /// In en, this message translates to:
  /// **'Tablet location'**
  String get settingsTabletLocation;

  /// No description provided for @settingsNotLinked.
  ///
  /// In en, this message translates to:
  /// **'Not linked'**
  String get settingsNotLinked;

  /// No description provided for @settingsReturnHome.
  ///
  /// In en, this message translates to:
  /// **'Return to home screen'**
  String get settingsReturnHome;

  /// No description provided for @settingsScreenOffInstead.
  ///
  /// In en, this message translates to:
  /// **'Screen off instead of screensaver'**
  String get settingsScreenOffInstead;

  /// No description provided for @settingsScreenOffInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Screen off'**
  String get settingsScreenOffInfoTitle;

  /// No description provided for @settingsScreenOffInfoBody.
  ///
  /// In en, this message translates to:
  /// **'Backlight off. Touch turns the screen back on.'**
  String get settingsScreenOffInfoBody;

  /// No description provided for @settingsTempOnScreensaver.
  ///
  /// In en, this message translates to:
  /// **'Temperature on screensaver'**
  String get settingsTempOnScreensaver;

  /// No description provided for @settingsRoom.
  ///
  /// In en, this message translates to:
  /// **'Room'**
  String get settingsRoom;

  /// No description provided for @settingsOutdoorTemp.
  ///
  /// In en, this message translates to:
  /// **'Outdoor temperature'**
  String get settingsOutdoorTemp;

  /// No description provided for @settingsNoTemperature.
  ///
  /// In en, this message translates to:
  /// **'No temperature'**
  String get settingsNoTemperature;

  /// No description provided for @settingsAlarmBeepSection.
  ///
  /// In en, this message translates to:
  /// **'ALARM BEEP'**
  String get settingsAlarmBeepSection;

  /// No description provided for @settingsAlarmBeepInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Alarm beep'**
  String get settingsAlarmBeepInfoTitle;

  /// No description provided for @settingsAlarmBeepInfoBody.
  ///
  /// In en, this message translates to:
  /// **'Volume of entry, exit, and arm tones on this panel. Set per tablet — useful without a separate siren.'**
  String get settingsAlarmBeepInfoBody;

  /// No description provided for @settingsAlarmBeepVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume on this screen'**
  String get settingsAlarmBeepVolume;

  /// No description provided for @settingsDoorbellSection.
  ///
  /// In en, this message translates to:
  /// **'DOORBELL'**
  String get settingsDoorbellSection;

  /// No description provided for @settingsKiosk.
  ///
  /// In en, this message translates to:
  /// **'Kiosk mode'**
  String get settingsKiosk;

  /// No description provided for @settingsKioskDisableConfirm.
  ///
  /// In en, this message translates to:
  /// **'Turn off kiosk mode?'**
  String get settingsKioskDisableConfirm;

  /// No description provided for @settingsSpotifySection.
  ///
  /// In en, this message translates to:
  /// **'SPOTIFY'**
  String get settingsSpotifySection;

  /// No description provided for @settingsSpotifyInfoBody.
  ///
  /// In en, this message translates to:
  /// **'Sign in once for this home — then Spotify works on every panel.\n\nCreate a free app once at developer.spotify.com. Paste Client ID and Client Secret here, and the Redirect URI exactly in that Spotify app.\n\nThe first time the browser shows a certificate warning. Choose Advanced → Continue until you see “Certificate OK”, then Connect Spotify.'**
  String get settingsSpotifyInfoBody;

  /// No description provided for @settingsSpotifyAllowCert.
  ///
  /// In en, this message translates to:
  /// **'Allow certificate'**
  String get settingsSpotifyAllowCert;

  /// No description provided for @settingsSpotifyConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect Spotify'**
  String get settingsSpotifyConnect;

  /// No description provided for @settingsSpotifyEditData.
  ///
  /// In en, this message translates to:
  /// **'Edit details'**
  String get settingsSpotifyEditData;

  /// No description provided for @settingsSpotifyConnectTitle.
  ///
  /// In en, this message translates to:
  /// **'Connect Spotify'**
  String get settingsSpotifyConnectTitle;

  /// No description provided for @settingsSpotifyConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not connect Spotify: {error}'**
  String settingsSpotifyConnectFailed(String error);

  /// No description provided for @settingsSpotifyCallbackUrl.
  ///
  /// In en, this message translates to:
  /// **'Callback URL (if the page does not load)'**
  String get settingsSpotifyCallbackUrl;

  /// No description provided for @settingsSpotifySendUrl.
  ///
  /// In en, this message translates to:
  /// **'Send URL'**
  String get settingsSpotifySendUrl;

  /// No description provided for @settingsSpotifyUriCopied.
  ///
  /// In en, this message translates to:
  /// **'Redirect URI copied'**
  String get settingsSpotifyUriCopied;

  /// No description provided for @settingsSpotifyClientId.
  ///
  /// In en, this message translates to:
  /// **'Client ID'**
  String get settingsSpotifyClientId;

  /// No description provided for @settingsSpotifyClientSecret.
  ///
  /// In en, this message translates to:
  /// **'Client Secret'**
  String get settingsSpotifyClientSecret;

  /// No description provided for @roleInstaller.
  ///
  /// In en, this message translates to:
  /// **'Installer'**
  String get roleInstaller;

  /// No description provided for @roleSuperUser.
  ///
  /// In en, this message translates to:
  /// **'Super user'**
  String get roleSuperUser;

  /// No description provided for @roleUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get roleUser;

  /// No description provided for @roleGuest.
  ///
  /// In en, this message translates to:
  /// **'Guest'**
  String get roleGuest;

  /// No description provided for @alarmTitle.
  ///
  /// In en, this message translates to:
  /// **'Alarm'**
  String get alarmTitle;

  /// No description provided for @alarmPresent.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get alarmPresent;

  /// No description provided for @alarmAway.
  ///
  /// In en, this message translates to:
  /// **'Away'**
  String get alarmAway;

  /// No description provided for @alarmDisarm.
  ///
  /// In en, this message translates to:
  /// **'Disarm'**
  String get alarmDisarm;

  /// No description provided for @alarmArmAnyway.
  ///
  /// In en, this message translates to:
  /// **'Arm anyway'**
  String get alarmArmAnyway;

  /// No description provided for @alarmClear.
  ///
  /// In en, this message translates to:
  /// **'Clear alarm'**
  String get alarmClear;

  /// No description provided for @alarmPrevPartition.
  ///
  /// In en, this message translates to:
  /// **'Previous partition'**
  String get alarmPrevPartition;

  /// No description provided for @alarmNextPartition.
  ///
  /// In en, this message translates to:
  /// **'Next partition'**
  String get alarmNextPartition;

  /// No description provided for @alarmFire.
  ///
  /// In en, this message translates to:
  /// **'Fire!'**
  String get alarmFire;

  /// No description provided for @alarmBurglary.
  ///
  /// In en, this message translates to:
  /// **'Burglary!'**
  String get alarmBurglary;

  /// No description provided for @alarmEntry.
  ///
  /// In en, this message translates to:
  /// **'Entry!'**
  String get alarmEntry;

  /// No description provided for @alarmExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get alarmExit;

  /// No description provided for @alarmOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get alarmOn;

  /// No description provided for @alarmOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get alarmOff;

  /// No description provided for @roomScenes.
  ///
  /// In en, this message translates to:
  /// **'SCENES'**
  String get roomScenes;

  /// No description provided for @systemFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get systemFavorites;

  /// No description provided for @systemNoFavoritesYet.
  ///
  /// In en, this message translates to:
  /// **'No favorites yet'**
  String get systemNoFavoritesYet;

  /// No description provided for @systemNoDevicesYet.
  ///
  /// In en, this message translates to:
  /// **'No devices yet'**
  String get systemNoDevicesYet;

  /// No description provided for @systemNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get systemNotifications;

  /// No description provided for @deviceOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get deviceOpen;

  /// No description provided for @deviceStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get deviceStop;

  /// No description provided for @deviceClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get deviceClose;

  /// No description provided for @deviceSlats.
  ///
  /// In en, this message translates to:
  /// **'Slats'**
  String get deviceSlats;

  /// No description provided for @deviceMode.
  ///
  /// In en, this message translates to:
  /// **'MODE'**
  String get deviceMode;

  /// No description provided for @deviceFan.
  ///
  /// In en, this message translates to:
  /// **'FAN'**
  String get deviceFan;

  /// No description provided for @deviceLevel.
  ///
  /// In en, this message translates to:
  /// **'LEVEL'**
  String get deviceLevel;

  /// No description provided for @deviceBoost.
  ///
  /// In en, this message translates to:
  /// **'Boost'**
  String get deviceBoost;

  /// No description provided for @deviceAbsent.
  ///
  /// In en, this message translates to:
  /// **'Away'**
  String get deviceAbsent;

  /// No description provided for @devicePresent.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get devicePresent;

  /// No description provided for @deviceSetpoint.
  ///
  /// In en, this message translates to:
  /// **'SETPOINT'**
  String get deviceSetpoint;

  /// No description provided for @deviceOn.
  ///
  /// In en, this message translates to:
  /// **'ON'**
  String get deviceOn;

  /// No description provided for @deviceOff.
  ///
  /// In en, this message translates to:
  /// **'OFF'**
  String get deviceOff;

  /// No description provided for @sceneEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Scene'**
  String get sceneEditorTitle;

  /// No description provided for @sceneEditorNew.
  ///
  /// In en, this message translates to:
  /// **'New scene'**
  String get sceneEditorNew;

  /// No description provided for @sceneEditorName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get sceneEditorName;

  /// No description provided for @sceneEditorIcon.
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get sceneEditorIcon;

  /// No description provided for @sceneEditorDevices.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get sceneEditorDevices;

  /// No description provided for @sceneEditorEmpty.
  ///
  /// In en, this message translates to:
  /// **'No devices in this scene yet'**
  String get sceneEditorEmpty;

  /// No description provided for @sceneEditorSave.
  ///
  /// In en, this message translates to:
  /// **'Save scene'**
  String get sceneEditorSave;

  /// No description provided for @sceneRunFailed.
  ///
  /// In en, this message translates to:
  /// **'Scene failed: {error}'**
  String sceneRunFailed(String error);

  /// No description provided for @intercomAnswer.
  ///
  /// In en, this message translates to:
  /// **'ANSWER'**
  String get intercomAnswer;

  /// No description provided for @intercomHangUp.
  ///
  /// In en, this message translates to:
  /// **'HANG UP'**
  String get intercomHangUp;

  /// No description provided for @intercomHungUp.
  ///
  /// In en, this message translates to:
  /// **'HUNG UP'**
  String get intercomHungUp;

  /// No description provided for @intercomBusy.
  ///
  /// In en, this message translates to:
  /// **'BUSY'**
  String get intercomBusy;

  /// No description provided for @intercomDoorOpen.
  ///
  /// In en, this message translates to:
  /// **'Open door'**
  String get intercomDoorOpen;

  /// No description provided for @intercomMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get intercomMute;

  /// No description provided for @intercomUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get intercomUnmute;

  /// No description provided for @energyTitle.
  ///
  /// In en, this message translates to:
  /// **'Energy'**
  String get energyTitle;

  /// No description provided for @energyPower.
  ///
  /// In en, this message translates to:
  /// **'Power'**
  String get energyPower;

  /// No description provided for @energyToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get energyToday;

  /// No description provided for @energyMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get energyMonth;

  /// No description provided for @energyImport.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get energyImport;

  /// No description provided for @energyExport.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get energyExport;

  /// No description provided for @energySolar.
  ///
  /// In en, this message translates to:
  /// **'Solar'**
  String get energySolar;

  /// No description provided for @energyBattery.
  ///
  /// In en, this message translates to:
  /// **'Battery'**
  String get energyBattery;

  /// No description provided for @energyGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get energyGrid;

  /// No description provided for @pairTitle.
  ///
  /// In en, this message translates to:
  /// **'Link device'**
  String get pairTitle;

  /// No description provided for @pairCodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get pairCodeLabel;

  /// No description provided for @pairSubmit.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get pairSubmit;

  /// No description provided for @pairInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid or expired code'**
  String get pairInvalid;

  /// No description provided for @passwordChangeTitle.
  ///
  /// In en, this message translates to:
  /// **'Change code'**
  String get passwordChangeTitle;

  /// No description provided for @passwordChangeCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current code'**
  String get passwordChangeCurrent;

  /// No description provided for @passwordChangeNew.
  ///
  /// In en, this message translates to:
  /// **'New code'**
  String get passwordChangeNew;

  /// No description provided for @passwordChangeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm new code'**
  String get passwordChangeConfirm;

  /// No description provided for @bannerNoServer.
  ///
  /// In en, this message translates to:
  /// **'No connection to the server. Reconnecting…'**
  String get bannerNoServer;

  /// No description provided for @bannerUpdateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get bannerUpdateAvailable;

  /// No description provided for @bannerUpdateAction.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get bannerUpdateAction;

  /// No description provided for @bannerDownloadingApp.
  ///
  /// In en, this message translates to:
  /// **'Downloading app… {mb} MB. Then confirm Install on the tablet.'**
  String bannerDownloadingApp(String mb);

  /// No description provided for @bannerUpdateDuration.
  ///
  /// In en, this message translates to:
  /// **'Updating usually takes 1–3 minutes.'**
  String get bannerUpdateDuration;

  /// No description provided for @bannerKnxSabotage.
  ///
  /// In en, this message translates to:
  /// **'KNX sabotage detected'**
  String get bannerKnxSabotage;

  /// No description provided for @sabotageShort.
  ///
  /// In en, this message translates to:
  /// **'Sabotage'**
  String get sabotageShort;

  /// No description provided for @confirmGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirmGenericTitle;

  /// No description provided for @camerasTitle.
  ///
  /// In en, this message translates to:
  /// **'Cameras'**
  String get camerasTitle;

  /// No description provided for @camerasEmpty.
  ///
  /// In en, this message translates to:
  /// **'No cameras'**
  String get camerasEmpty;

  /// No description provided for @camerasLive.
  ///
  /// In en, this message translates to:
  /// **'LIVE'**
  String get camerasLive;

  /// Dutch WTW; EN = heat recovery unit (HRU)
  ///
  /// In en, this message translates to:
  /// **'Heat recovery unit (HRU)'**
  String get wtwTitle;

  /// No description provided for @wtwPickTypeHint.
  ///
  /// In en, this message translates to:
  /// **'Choose the HRU type in the installer'**
  String get wtwPickTypeHint;

  /// No description provided for @wtwConfigMissing.
  ///
  /// In en, this message translates to:
  /// **'HRU configuration missing'**
  String get wtwConfigMissing;

  /// No description provided for @astroSunrise.
  ///
  /// In en, this message translates to:
  /// **'Sunrise'**
  String get astroSunrise;

  /// No description provided for @astroSunset.
  ///
  /// In en, this message translates to:
  /// **'Sunset'**
  String get astroSunset;

  /// No description provided for @scheduleWait.
  ///
  /// In en, this message translates to:
  /// **'Wait time'**
  String get scheduleWait;

  /// No description provided for @fnLighting.
  ///
  /// In en, this message translates to:
  /// **'Lighting'**
  String get fnLighting;

  /// No description provided for @fnSwitching.
  ///
  /// In en, this message translates to:
  /// **'Switching'**
  String get fnSwitching;

  /// No description provided for @fnClimate.
  ///
  /// In en, this message translates to:
  /// **'Climate'**
  String get fnClimate;

  /// No description provided for @fnShading.
  ///
  /// In en, this message translates to:
  /// **'Shading'**
  String get fnShading;

  /// No description provided for @fnVentilation.
  ///
  /// In en, this message translates to:
  /// **'Ventilation'**
  String get fnVentilation;

  /// No description provided for @fnFireplace.
  ///
  /// In en, this message translates to:
  /// **'Fireplace'**
  String get fnFireplace;

  /// No description provided for @fnCameras.
  ///
  /// In en, this message translates to:
  /// **'Cameras'**
  String get fnCameras;

  /// No description provided for @fnIntercom.
  ///
  /// In en, this message translates to:
  /// **'Intercom'**
  String get fnIntercom;

  /// No description provided for @fnAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get fnAudio;

  /// No description provided for @fnNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get fnNotifications;

  /// No description provided for @fnMisc.
  ///
  /// In en, this message translates to:
  /// **'Misc'**
  String get fnMisc;

  /// No description provided for @fnAlarm.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get fnAlarm;

  /// No description provided for @settingsSchedulesInfoBodyMain.
  ///
  /// In en, this message translates to:
  /// **'Run scenes or devices automatically at a set time, or at sunrise and sunset.'**
  String get settingsSchedulesInfoBodyMain;

  /// No description provided for @settingsSchedulesNoEdit.
  ///
  /// In en, this message translates to:
  /// **'This account cannot edit schedules. Ask an administrator.'**
  String get settingsSchedulesNoEdit;

  /// No description provided for @settingsWallPanelHintOn.
  ///
  /// In en, this message translates to:
  /// **'Shown as wall panel · invite only with staff'**
  String get settingsWallPanelHintOn;

  /// No description provided for @settingsWallPanelHintStaff.
  ///
  /// In en, this message translates to:
  /// **'Recommended in public spaces'**
  String get settingsWallPanelHintStaff;

  /// No description provided for @settingsWallPanelHintUser.
  ///
  /// In en, this message translates to:
  /// **'Ask the owner to enable this'**
  String get settingsWallPanelHintUser;

  /// No description provided for @settingsWallPanelStaffOnlyOff.
  ///
  /// In en, this message translates to:
  /// **'Only the owner or installer can turn off wall panel mode.'**
  String get settingsWallPanelStaffOnlyOff;

  /// No description provided for @settingsPickTabletLocationFirst.
  ///
  /// In en, this message translates to:
  /// **'Choose tablet location first'**
  String get settingsPickTabletLocationFirst;

  /// No description provided for @settingsScreensaver.
  ///
  /// In en, this message translates to:
  /// **'Screensaver'**
  String get settingsScreensaver;

  /// No description provided for @settingsScreenOffAfter.
  ///
  /// In en, this message translates to:
  /// **'Screen off after'**
  String get settingsScreenOffAfter;

  /// No description provided for @settingsScreenOffSetTimeFirst.
  ///
  /// In en, this message translates to:
  /// **'Set a time under Screensaver first.'**
  String get settingsScreenOffSetTimeFirst;

  /// No description provided for @settingsDoorbellInfoBody.
  ///
  /// In en, this message translates to:
  /// **'Muting applies to this account on every screen you are signed in on.'**
  String get settingsDoorbellInfoBody;

  /// No description provided for @settingsDoorbellSilent.
  ///
  /// In en, this message translates to:
  /// **'Doorbell muted'**
  String get settingsDoorbellSilent;

  /// No description provided for @settingsDoorbellSilentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Muted on every screen of this account'**
  String get settingsDoorbellSilentSubtitle;

  /// No description provided for @settingsDoorbellTestOk.
  ///
  /// In en, this message translates to:
  /// **'Test ring sent. Close the app to see the call screen.'**
  String get settingsDoorbellTestOk;

  /// No description provided for @settingsDoorbellTestFail.
  ///
  /// In en, this message translates to:
  /// **'Test ring failed: {error}'**
  String settingsDoorbellTestFail(String error);

  /// No description provided for @settingsThemeScheduleLockedInfo.
  ///
  /// In en, this message translates to:
  /// **'Here you can only change the time. Name and action (light or dark) are fixed.'**
  String get settingsThemeScheduleLockedInfo;

  /// No description provided for @settingsRunNow.
  ///
  /// In en, this message translates to:
  /// **'Run now'**
  String get settingsRunNow;

  /// No description provided for @settingsNoPermission.
  ///
  /// In en, this message translates to:
  /// **'No permission'**
  String get settingsNoPermission;

  /// No description provided for @settingsKioskDisableMessage.
  ///
  /// In en, this message translates to:
  /// **'This tablet can then open the Android home screen again. Continue?'**
  String get settingsKioskDisableMessage;

  /// No description provided for @dashSignOutMessage.
  ///
  /// In en, this message translates to:
  /// **'Only for maintenance. You will need to sign in again afterwards.'**
  String get dashSignOutMessage;

  /// No description provided for @dashManageSystemsHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder. Button to show or hide.'**
  String get dashManageSystemsHint;

  /// No description provided for @deviceHalfOpen.
  ///
  /// In en, this message translates to:
  /// **'Half open'**
  String get deviceHalfOpen;

  /// No description provided for @deviceClosing.
  ///
  /// In en, this message translates to:
  /// **' — closing'**
  String get deviceClosing;

  /// No description provided for @deviceOpening.
  ///
  /// In en, this message translates to:
  /// **' — opening'**
  String get deviceOpening;

  /// No description provided for @deviceAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get deviceAuto;

  /// No description provided for @systemNoDevicesInSystem.
  ///
  /// In en, this message translates to:
  /// **'No devices in this system.'**
  String get systemNoDevicesInSystem;

  /// No description provided for @systemNoNotificationsConfigured.
  ///
  /// In en, this message translates to:
  /// **'No notifications configured'**
  String get systemNoNotificationsConfigured;

  /// No description provided for @systemPageNotFound.
  ///
  /// In en, this message translates to:
  /// **'Page not found'**
  String get systemPageNotFound;

  /// No description provided for @systemShortcutsAndDevices.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts and devices'**
  String get systemShortcutsAndDevices;

  /// No description provided for @systemOneActiveConfigured.
  ///
  /// In en, this message translates to:
  /// **'1 active · {count} configured'**
  String systemOneActiveConfigured(int count);

  /// No description provided for @systemNActiveConfigured.
  ///
  /// In en, this message translates to:
  /// **'{active} active · {count} configured'**
  String systemNActiveConfigured(int active, int count);

  /// No description provided for @systemOneNotification.
  ///
  /// In en, this message translates to:
  /// **'1 notification'**
  String get systemOneNotification;

  /// No description provided for @systemNNotifications.
  ///
  /// In en, this message translates to:
  /// **'{count} notifications'**
  String systemNNotifications(int count);

  /// No description provided for @systemNothingOn.
  ///
  /// In en, this message translates to:
  /// **'Nothing on'**
  String get systemNothingOn;

  /// No description provided for @systemOneDeviceOn.
  ///
  /// In en, this message translates to:
  /// **'1 device on'**
  String get systemOneDeviceOn;

  /// No description provided for @systemNDevicesOn.
  ///
  /// In en, this message translates to:
  /// **'{count} devices on'**
  String systemNDevicesOn(int count);

  /// No description provided for @systemOneDevice.
  ///
  /// In en, this message translates to:
  /// **'1 device'**
  String get systemOneDevice;

  /// No description provided for @systemNDevices.
  ///
  /// In en, this message translates to:
  /// **'{count} devices'**
  String systemNDevices(int count);

  /// No description provided for @actionNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get actionNext;

  /// No description provided for @scheduleDeleted.
  ///
  /// In en, this message translates to:
  /// **'This schedule has been deleted.'**
  String get scheduleDeleted;

  /// No description provided for @scheduleName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get scheduleName;

  /// No description provided for @scheduleWhen.
  ///
  /// In en, this message translates to:
  /// **'When'**
  String get scheduleWhen;

  /// No description provided for @scheduleCondition.
  ///
  /// In en, this message translates to:
  /// **'Condition'**
  String get scheduleCondition;

  /// No description provided for @scheduleAction.
  ///
  /// In en, this message translates to:
  /// **'Action'**
  String get scheduleAction;

  /// No description provided for @scheduleDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete schedule'**
  String get scheduleDelete;

  /// No description provided for @scheduleTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get scheduleTime;

  /// No description provided for @scheduleAstro.
  ///
  /// In en, this message translates to:
  /// **'Astro'**
  String get scheduleAstro;

  /// No description provided for @scheduleOffset.
  ///
  /// In en, this message translates to:
  /// **'OFFSET'**
  String get scheduleOffset;

  /// No description provided for @scheduleDays.
  ///
  /// In en, this message translates to:
  /// **'DAYS'**
  String get scheduleDays;

  /// No description provided for @scheduleLimit.
  ///
  /// In en, this message translates to:
  /// **'LIMIT'**
  String get scheduleLimit;

  /// No description provided for @scheduleAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get scheduleAdvanced;

  /// No description provided for @scheduleActiveWindow.
  ///
  /// In en, this message translates to:
  /// **'ACTIVE WINDOW'**
  String get scheduleActiveWindow;

  /// No description provided for @scheduleNotBefore.
  ///
  /// In en, this message translates to:
  /// **'Not before'**
  String get scheduleNotBefore;

  /// No description provided for @scheduleNotAfter.
  ///
  /// In en, this message translates to:
  /// **'Not after'**
  String get scheduleNotAfter;

  /// No description provided for @scheduleWindowUntil.
  ///
  /// In en, this message translates to:
  /// **'Window until'**
  String get scheduleWindowUntil;

  /// No description provided for @scheduleCatchUp.
  ///
  /// In en, this message translates to:
  /// **'Catch up when enabling'**
  String get scheduleCatchUp;

  /// No description provided for @confirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirmTitle;

  /// No description provided for @sceneLevel.
  ///
  /// In en, this message translates to:
  /// **'LEVEL'**
  String get sceneLevel;

  /// No description provided for @scenePositionClosed.
  ///
  /// In en, this message translates to:
  /// **'POSITION (100 = CLOSED)'**
  String get scenePositionClosed;

  /// No description provided for @sceneSlats.
  ///
  /// In en, this message translates to:
  /// **'SLATS'**
  String get sceneSlats;

  /// No description provided for @sceneStandN.
  ///
  /// In en, this message translates to:
  /// **'Level {n}'**
  String sceneStandN(int n);

  /// No description provided for @sceneIgnore.
  ///
  /// In en, this message translates to:
  /// **'ignore'**
  String get sceneIgnore;

  /// No description provided for @sceneOscillation.
  ///
  /// In en, this message translates to:
  /// **'OSCILLATION'**
  String get sceneOscillation;

  /// No description provided for @sceneNone.
  ///
  /// In en, this message translates to:
  /// **'NONE'**
  String get sceneNone;

  /// No description provided for @scenePlay.
  ///
  /// In en, this message translates to:
  /// **'PLAY'**
  String get scenePlay;

  /// No description provided for @scenePause.
  ///
  /// In en, this message translates to:
  /// **'PAUSE'**
  String get scenePause;

  /// No description provided for @sceneStop.
  ///
  /// In en, this message translates to:
  /// **'STOP'**
  String get sceneStop;

  /// No description provided for @sceneNoFavorite.
  ///
  /// In en, this message translates to:
  /// **'No favorite'**
  String get sceneNoFavorite;

  /// No description provided for @sceneSetVolume.
  ///
  /// In en, this message translates to:
  /// **'Set volume'**
  String get sceneSetVolume;

  /// No description provided for @sceneVolume.
  ///
  /// In en, this message translates to:
  /// **'VOLUME'**
  String get sceneVolume;

  /// No description provided for @sceneColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get sceneColor;

  /// No description provided for @sceneCwWw.
  ///
  /// In en, this message translates to:
  /// **'CW / WW'**
  String get sceneCwWw;

  /// No description provided for @sceneBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get sceneBrightness;

  /// No description provided for @sceneWhiteW.
  ///
  /// In en, this message translates to:
  /// **'White (W)'**
  String get sceneWhiteW;

  /// No description provided for @sceneColorTemp.
  ///
  /// In en, this message translates to:
  /// **'Color temperature (warm → cool)'**
  String get sceneColorTemp;

  /// No description provided for @sceneGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get sceneGeneral;

  /// No description provided for @sceneAddDevices.
  ///
  /// In en, this message translates to:
  /// **'Add devices'**
  String get sceneAddDevices;

  /// No description provided for @sceneCurrentState.
  ///
  /// In en, this message translates to:
  /// **'Current state'**
  String get sceneCurrentState;

  /// No description provided for @sceneDevicesInScene.
  ///
  /// In en, this message translates to:
  /// **'DEVICES IN THIS SCENE'**
  String get sceneDevicesInScene;

  /// No description provided for @sceneNoDevicesYet.
  ///
  /// In en, this message translates to:
  /// **'No devices yet'**
  String get sceneNoDevicesYet;

  /// No description provided for @sceneBuildings.
  ///
  /// In en, this message translates to:
  /// **'Buildings'**
  String get sceneBuildings;

  /// No description provided for @sceneBuildingsHint.
  ///
  /// In en, this message translates to:
  /// **'The scene appears in every checked building.'**
  String get sceneBuildingsHint;

  /// No description provided for @pairIntro.
  ///
  /// In en, this message translates to:
  /// **'On a signed-in screen (Settings → Link device) ask for a code. Scan the QR or type the code.'**
  String get pairIntro;

  /// No description provided for @pairServerLabel.
  ///
  /// In en, this message translates to:
  /// **'Server (home)'**
  String get pairServerLabel;

  /// No description provided for @pairCodeOrLink.
  ///
  /// In en, this message translates to:
  /// **'Pairing code or link'**
  String get pairCodeOrLink;

  /// No description provided for @pairLoginWithPassword.
  ///
  /// In en, this message translates to:
  /// **'Sign in with password'**
  String get pairLoginWithPassword;

  /// No description provided for @inviteTitle.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get inviteTitle;

  /// No description provided for @inviteFor.
  ///
  /// In en, this message translates to:
  /// **'Invitation for {name}'**
  String inviteFor(String name);

  /// No description provided for @inviteInfoBody.
  ///
  /// In en, this message translates to:
  /// **'Valid 48 hours, one-time use. A new invitation cancels the previous one.'**
  String get inviteInfoBody;

  /// No description provided for @inviteSms.
  ///
  /// In en, this message translates to:
  /// **'SMS'**
  String get inviteSms;

  /// No description provided for @inviteWhatsApp.
  ///
  /// In en, this message translates to:
  /// **'WhatsApp'**
  String get inviteWhatsApp;

  /// No description provided for @inviteEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get inviteEmail;

  /// No description provided for @inviteCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get inviteCopy;

  /// No description provided for @inviteCopied.
  ///
  /// In en, this message translates to:
  /// **'Message copied'**
  String get inviteCopied;

  /// No description provided for @inviteOpenAppFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open an app; use Copy.'**
  String get inviteOpenAppFailed;

  /// No description provided for @inviteAgain.
  ///
  /// In en, this message translates to:
  /// **'Again'**
  String get inviteAgain;

  /// No description provided for @usersAddUser.
  ///
  /// In en, this message translates to:
  /// **'Add user'**
  String get usersAddUser;

  /// No description provided for @usersNewUser.
  ///
  /// In en, this message translates to:
  /// **'New user'**
  String get usersNewUser;

  /// No description provided for @usersUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get usersUser;

  /// No description provided for @usersDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get usersDisplayName;

  /// No description provided for @usersRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get usersRole;

  /// No description provided for @usersInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get usersInvite;

  /// No description provided for @usersDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete user'**
  String get usersDelete;

  /// No description provided for @usersInstallerHint.
  ///
  /// In en, this message translates to:
  /// **'Installer has full access, including technical configuration. This account exists by default; turn the switch off in the list when the installer is done.'**
  String get usersInstallerHint;

  /// No description provided for @usersSuperUserHint.
  ///
  /// In en, this message translates to:
  /// **'Super user (owner) sees everything in the app except technical configuration. Can create users and co-superusers, and turn off the installer in the list.'**
  String get usersSuperUserHint;

  /// No description provided for @usersLinkedDevices.
  ///
  /// In en, this message translates to:
  /// **'Linked devices'**
  String get usersLinkedDevices;

  /// No description provided for @inviteInfoBodyFull.
  ///
  /// In en, this message translates to:
  /// **'Send the link to that person. Tapping opens the app or browser and signs them into their account, at home and on the go. If they are next to you, let them scan the QR.\n\nValid 48 hours, one-time use. A new invitation cancels the previous one. Owner or installer only — also from a wall panel.'**
  String get inviteInfoBodyFull;

  /// No description provided for @pairDevicesYours.
  ///
  /// In en, this message translates to:
  /// **'Your devices'**
  String get pairDevicesYours;

  /// No description provided for @pairDevicesStaffHint.
  ///
  /// In en, this message translates to:
  /// **'New phone or tablet? Open Users, choose the person and tap Invite. Only the owner or installer may do that (also from a wall panel).'**
  String get pairDevicesStaffHint;

  /// No description provided for @pairDevicesUserHint.
  ///
  /// In en, this message translates to:
  /// **'Only the owner or installer can invite a device. Ask them for an invitation for your account. Here you see which devices currently belong to you.'**
  String get pairDevicesUserHint;

  /// No description provided for @passwordChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a password'**
  String get passwordChooseTitle;

  /// No description provided for @passwordChooseBody.
  ///
  /// In en, this message translates to:
  /// **'This is the first time. The supplied password will no longer work afterwards. Choose at least 8 characters. Keep it safe. Another admin account can change it later. If that fails, reset it on the Archie OS server with docker/wachtwoord.sh.'**
  String get passwordChooseBody;

  /// No description provided for @passwordNew.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get passwordNew;

  /// No description provided for @passwordRepeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat password'**
  String get passwordRepeat;

  /// No description provided for @loginDemo.
  ///
  /// In en, this message translates to:
  /// **'Demo'**
  String get loginDemo;

  /// No description provided for @versionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String versionLabel(String version);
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
      <String>['en', 'nl'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'nl':
      return AppLocalizationsNl();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
