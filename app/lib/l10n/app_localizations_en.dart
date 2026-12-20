// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get loginWelcomeTitle => 'Welcome home.';

  @override
  String get loginSubtitle => 'Sign in to take control of the ambience.';

  @override
  String get loginUserLabel => 'Username';

  @override
  String get loginPasswordLabel => 'Code';

  @override
  String get loginAction => 'Log in';

  @override
  String get loginErrorBadCredentials => 'Incorrect username or password';

  @override
  String get loginErrorNetwork =>
      'Cannot reach the server. Start the backend (port 4000) and try again.';

  @override
  String get loginOpen => 'Open';

  @override
  String get installerLoginTitle => 'Installer configuration';

  @override
  String get installerLoginDescription =>
      'Sign in with an administrator account to edit the house, devices, and KNX.';

  @override
  String get installerLoginAdminOnlyError =>
      'Only administrator accounts can sign in to the installer app.';

  @override
  String get actionBack => 'Back';

  @override
  String get actionSave => 'Save';

  @override
  String get actionDone => 'Done';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionRetry => 'Retry';

  @override
  String get actionOpen => 'Open';

  @override
  String get actionClose => 'Close';

  @override
  String get actionSignOut => 'Sign out';

  @override
  String get actionContinue => 'Continue';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get actionUpdate => 'Update';

  @override
  String get actionInstall => 'Install';

  @override
  String get actionDisconnect => 'Disconnect';

  @override
  String get actionEdit => 'Edit';

  @override
  String get actionAdd => 'Add';

  @override
  String get actionStart => 'Start';

  @override
  String get actionStop => 'Stop';

  @override
  String get actionYes => 'Yes';

  @override
  String get actionNo => 'No';

  @override
  String get actionReady => 'Ready';

  @override
  String get actionSend => 'Send';

  @override
  String get commonOn => 'On';

  @override
  String get commonOff => 'Off';

  @override
  String get commonOffline => 'Offline';

  @override
  String get mediaStopped => 'Stopped';

  @override
  String get mediaPaused => 'Paused';

  @override
  String get mediaStarting => 'Starting…';

  @override
  String get colorTemperature => 'Color temperature';

  @override
  String get commonAuto => 'Auto';

  @override
  String get commonNone => 'None';

  @override
  String get commonUnknown => 'Unknown';

  @override
  String get commonError => 'Error';

  @override
  String get commonLoading => 'Loading…';

  @override
  String commonFailed(String error) {
    return 'Failed: $error';
  }

  @override
  String commonSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String commonLoadFailed(String error) {
    return 'Could not load: $error';
  }

  @override
  String get greetingNight => 'Good night';

  @override
  String get greetingMorning => 'Good morning';

  @override
  String get greetingAfternoon => 'Good afternoon';

  @override
  String get greetingEvening => 'Good evening';

  @override
  String get dashRooms => 'ROOMS';

  @override
  String get dashScenes => 'SCENES';

  @override
  String get dashSystems => 'SYSTEMS';

  @override
  String get dashFavorites => 'Favorites';

  @override
  String get dashAlarm => 'Security';

  @override
  String get dashEnergy => 'Energy';

  @override
  String get dashCharts => 'Charts';

  @override
  String get dashNoCharts => 'No charts';

  @override
  String get dashNoChartsYet => 'No charts for this account yet.';

  @override
  String get systemFavoritesSubtitle => 'Shortcuts and devices';

  @override
  String get systemNoFavoritesHint =>
      'No favorites yet.\nStar a device or function group in a room.';

  @override
  String get dashNoScenesInBuilding => 'No scenes in this building';

  @override
  String get dashNoSystemsInBuilding => 'No systems in this building';

  @override
  String get dashNoDevices => 'No devices.';

  @override
  String get dashReorderBuildings => 'Reorder buildings';

  @override
  String get dashReorderFloors => 'Reorder floors';

  @override
  String get dashReorderScenes => 'Reorder scenes';

  @override
  String get dashReorderRooms => 'Reorder rooms';

  @override
  String get dashManageSystems => 'Manage systems';

  @override
  String get dashSignOutConfirm => 'Sign out on this panel?';

  @override
  String get dashNoServerConnection =>
      'No connection to the server. Reconnecting…';

  @override
  String get dashTechConfig => 'Technical configuration';

  @override
  String get dashLightingActive => 'Lighting on';

  @override
  String get dashHeaterActive => 'Heater on';

  @override
  String get dashFireplaceActive => 'Fireplace on';

  @override
  String get dashAcActive => 'Air conditioning on';

  @override
  String get dashMusicPlaying => 'Music playing';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsHouses => 'Homes';

  @override
  String get settingsHousesSubtitleSwitch => 'Switch between servers';

  @override
  String get settingsAppearanceMenuTitle => 'Display';

  @override
  String get settingsAppearanceMenuSubtitle =>
      'Light, dark, or automatic · language';

  @override
  String get settingsAppearanceSection => 'DISPLAY';

  @override
  String settingsAppearanceInfo(String autoHint) {
    return 'Choose light, dark, or automatic.\n\n$autoHint';
  }

  @override
  String get settingsAppearanceAutoHintOn =>
      'Auto switches according to the light and dark times below.';

  @override
  String get settingsAppearanceAutoHintOff =>
      'Light or dark stays fixed until you choose Auto.';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeAuto => 'Auto';

  @override
  String get settingsLanguageTitle => 'Language';

  @override
  String get settingsLanguageInfo =>
      'Choose Dutch or English for Archie Home. System follows the device language when Dutch or English is available.';

  @override
  String get settingsLanguageSystem => 'System';

  @override
  String get settingsLanguageDutch => 'Dutch';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsDoorbell => 'Doorbell';

  @override
  String get settingsDoorbellSubtitle => 'Mute for this account';

  @override
  String get settingsAutomation => 'Automation';

  @override
  String get settingsAutomationSubtitle => 'Schedules and optional logic';

  @override
  String get settingsDevices => 'Devices';

  @override
  String get settingsDevicesSubtitleStaff => 'Your sessions · invite via Users';

  @override
  String get settingsDevicesSubtitleUser => 'Your linked screens';

  @override
  String get settingsScreenClean => 'Clean screen';

  @override
  String get settingsScreenCleanSubtitle => '20 seconds with no touch response';

  @override
  String get settingsWallTablet => 'Wall tablet';

  @override
  String get settingsWallTabletSubtitle => 'This screen only';

  @override
  String get settingsSpotify => 'Spotify';

  @override
  String get settingsSpotifySubtitle => 'Account for this home';

  @override
  String get settingsKnxScenes => 'KNX scenes';

  @override
  String get settingsKnxScenesSubtitle => 'Adjust KNX scene values yourself';

  @override
  String get settingsUsers => 'Users';

  @override
  String get settingsUsersSubtitleInstaller => 'Accounts, roles, and access';

  @override
  String get settingsUsersSubtitleAdmin => 'Accounts, access, block installer';

  @override
  String settingsSignedInAs(String user, String role) {
    return 'Signed in as $user · $role';
  }

  @override
  String get settingsSchedulesSection => 'SCHEDULES';

  @override
  String get settingsSchedulesInfoTitle => 'Schedules';

  @override
  String get settingsSchedulesInfoBody =>
      'Run actions at a set time or by sunrise/sunset. Optional logic can combine conditions.';

  @override
  String settingsSchedulesLoadFailed(String error) {
    return 'Could not load schedules: $error';
  }

  @override
  String settingsScheduleStarted(String name) {
    return '$name started';
  }

  @override
  String get settingsWallPanelSection => 'WALL PANEL';

  @override
  String get settingsWallPanelSubtitle => 'This screen in the device list';

  @override
  String get settingsWallPanelInfoTitle => 'Wall panel mode';

  @override
  String get settingsWallPanelInfoBody =>
      'Turn this on for a wall-mounted tablet. The device is shown as a wall panel in the session list.\n\nInviting phones: only with owner or installer login. A regular user on this screen cannot do that.\n\nOnly the owner or installer may turn this off.';

  @override
  String get settingsWallPanelToggle => 'This is a wall panel';

  @override
  String get settingsWallTabletSection => 'WALL TABLET';

  @override
  String get settingsWallTabletInfoTitle => 'Wall tablet';

  @override
  String get settingsWallTabletInfoBody =>
      'These settings apply only to this device. On a phone or in the browser they do not affect the wall tablet.\n\nAfter inactivity this screen returns home, then a clock screensaver. In a bedroom you can enable standby: the screen turns off and the backlight goes out.\n\nLink the location where this tablet is mounted. Optionally the screensaver shows a room temperature. Outdoor temperature only if Technical configuration → KNX → Display on bus has an outdoor-temp GA.\n\nDisable the screensaver while that room’s music player is fullscreen.';

  @override
  String settingsWallTabletLoadFailed(String error) {
    return 'Wall tablet settings: $error';
  }

  @override
  String get settingsIdleScreensaver => 'Idle & screensaver';

  @override
  String get settingsNoScreensaverMedia =>
      'No screensaver while media player is open';

  @override
  String get settingsTabletLocation => 'Tablet location';

  @override
  String get settingsNotLinked => 'Not linked';

  @override
  String get settingsReturnHome => 'Return to home screen';

  @override
  String get settingsScreenOffInstead => 'Screen off instead of screensaver';

  @override
  String get settingsScreenOffInfoTitle => 'Screen off';

  @override
  String get settingsScreenOffInfoBody =>
      'Backlight off. Touch turns the screen back on.';

  @override
  String get settingsTempOnScreensaver => 'Temperature on screensaver';

  @override
  String get settingsRoom => 'Room';

  @override
  String get settingsOutdoorTemp => 'Outdoor temperature';

  @override
  String get settingsNoTemperature => 'No temperature';

  @override
  String get settingsAlarmBeepSection => 'ALARM BEEP';

  @override
  String get settingsAlarmBeepInfoTitle => 'Alarm beep';

  @override
  String get settingsAlarmBeepInfoBody =>
      'Volume of entry, exit, and arm tones on this panel. Set per tablet — useful without a separate siren.';

  @override
  String get settingsAlarmBeepVolume => 'Volume on this screen';

  @override
  String get settingsDoorbellSection => 'DOORBELL';

  @override
  String get settingsKiosk => 'Kiosk mode';

  @override
  String get settingsKioskDisableConfirm => 'Turn off kiosk mode?';

  @override
  String get settingsSpotifySection => 'SPOTIFY';

  @override
  String get settingsSpotifyInfoBody =>
      'Sign in once for this home — then Spotify works on every panel.\n\nCreate a free app once at developer.spotify.com. Paste Client ID and Client Secret here, and the Redirect URI exactly in that Spotify app.\n\nThe first time the browser shows a certificate warning. Choose Advanced → Continue until you see “Certificate OK”, then Connect Spotify.';

  @override
  String get settingsSpotifyAllowCert => 'Allow certificate';

  @override
  String get settingsSpotifyConnect => 'Connect Spotify';

  @override
  String get settingsSpotifyEditData => 'Edit details';

  @override
  String get settingsSpotifyConnectTitle => 'Connect Spotify';

  @override
  String settingsSpotifyConnectFailed(String error) {
    return 'Could not connect Spotify: $error';
  }

  @override
  String get settingsSpotifyCallbackUrl =>
      'Callback URL (if the page does not load)';

  @override
  String get settingsSpotifySendUrl => 'Send URL';

  @override
  String get settingsSpotifyUriCopied => 'Redirect URI copied';

  @override
  String get settingsSpotifyClientId => 'Client ID';

  @override
  String get settingsSpotifyClientSecret => 'Client Secret';

  @override
  String get roleInstaller => 'Installer';

  @override
  String get roleSuperUser => 'Super user';

  @override
  String get roleUser => 'User';

  @override
  String get roleGuest => 'Guest';

  @override
  String get alarmTitle => 'Alarm';

  @override
  String get alarmPresent => 'Home';

  @override
  String get alarmAway => 'Away';

  @override
  String get alarmDisarm => 'Disarm';

  @override
  String get alarmArmAnyway => 'Arm anyway';

  @override
  String get alarmClear => 'Clear alarm';

  @override
  String get alarmPrevPartition => 'Previous partition';

  @override
  String get alarmNextPartition => 'Next partition';

  @override
  String get alarmFire => 'Fire!';

  @override
  String get alarmBurglary => 'Burglary!';

  @override
  String get alarmEntry => 'Entry!';

  @override
  String get alarmExit => 'Exit';

  @override
  String get alarmOn => 'On';

  @override
  String get alarmOff => 'Off';

  @override
  String get roomScenes => 'SCENES';

  @override
  String get systemFavorites => 'Favorites';

  @override
  String get systemNoFavoritesYet => 'No favorites yet';

  @override
  String get systemNoDevicesYet => 'No devices yet';

  @override
  String get systemNotifications => 'Notifications';

  @override
  String get deviceOpen => 'Open';

  @override
  String get deviceStop => 'Stop';

  @override
  String get deviceClose => 'Close';

  @override
  String get deviceSlats => 'Slats';

  @override
  String get deviceMode => 'MODE';

  @override
  String get deviceFan => 'FAN';

  @override
  String get deviceLevel => 'LEVEL';

  @override
  String get deviceBoost => 'Boost';

  @override
  String get deviceAbsent => 'Away';

  @override
  String get devicePresent => 'Home';

  @override
  String get deviceSetpoint => 'SETPOINT';

  @override
  String get deviceOn => 'ON';

  @override
  String get deviceOff => 'OFF';

  @override
  String get sceneEditorTitle => 'Scene';

  @override
  String get sceneEditorNew => 'New scene';

  @override
  String get sceneEditorName => 'Name';

  @override
  String get sceneEditorIcon => 'Icon';

  @override
  String get sceneEditorDevices => 'Devices';

  @override
  String get sceneEditorEmpty => 'No devices in this scene yet';

  @override
  String get sceneEditorSave => 'Save scene';

  @override
  String sceneRunFailed(String error) {
    return 'Scene failed: $error';
  }

  @override
  String get intercomAnswer => 'ANSWER';

  @override
  String get intercomHangUp => 'HANG UP';

  @override
  String get intercomHungUp => 'HUNG UP';

  @override
  String get intercomBusy => 'BUSY';

  @override
  String get intercomDoorOpen => 'Open door';

  @override
  String get intercomMute => 'Mute';

  @override
  String get intercomUnmute => 'Unmute';

  @override
  String get energyTitle => 'Energy';

  @override
  String get energyPower => 'Power';

  @override
  String get energyToday => 'Today';

  @override
  String get energyMonth => 'This month';

  @override
  String get energyImport => 'Import';

  @override
  String get energyExport => 'Export';

  @override
  String get energySolar => 'Solar';

  @override
  String get energyBattery => 'Battery';

  @override
  String get energyGrid => 'Grid';

  @override
  String get pairTitle => 'Link device';

  @override
  String get pairCodeLabel => 'Code';

  @override
  String get pairSubmit => 'Link';

  @override
  String get pairInvalid => 'Invalid or expired code';

  @override
  String get passwordChangeTitle => 'Change code';

  @override
  String get passwordChangeCurrent => 'Current code';

  @override
  String get passwordChangeNew => 'New code';

  @override
  String get passwordChangeConfirm => 'Confirm new code';

  @override
  String get bannerNoServer => 'No connection to the server. Reconnecting…';

  @override
  String get bannerUpdateAvailable => 'Update available';

  @override
  String get bannerUpdateAction => 'Update';

  @override
  String bannerDownloadingApp(String mb) {
    return 'Downloading app… $mb MB. Then confirm Install on the tablet.';
  }

  @override
  String get bannerUpdateDuration => 'Updating usually takes 1–3 minutes.';

  @override
  String get bannerKnxSabotage => 'KNX sabotage detected';

  @override
  String get sabotageShort => 'Sabotage';

  @override
  String get confirmGenericTitle => 'Confirm';

  @override
  String get camerasTitle => 'Cameras';

  @override
  String get camerasEmpty => 'No cameras';

  @override
  String get camerasLive => 'LIVE';

  @override
  String get wtwTitle => 'Heat recovery unit (HRU)';

  @override
  String get wtwPickTypeHint => 'Choose the HRU type in the installer';

  @override
  String get wtwConfigMissing => 'HRU configuration missing';

  @override
  String get astroSunrise => 'Sunrise';

  @override
  String get astroSunset => 'Sunset';

  @override
  String get scheduleWait => 'Wait time';

  @override
  String get fnLighting => 'Lighting';

  @override
  String get fnSwitching => 'Switching';

  @override
  String get fnClimate => 'Climate';

  @override
  String get fnShading => 'Shading';

  @override
  String get fnVentilation => 'Ventilation';

  @override
  String get fnFireplace => 'Fireplace';

  @override
  String get fnCameras => 'Cameras';

  @override
  String get fnIntercom => 'Intercom';

  @override
  String get fnAudio => 'Audio';

  @override
  String get fnNotifications => 'Notifications';

  @override
  String get fnMisc => 'Misc';

  @override
  String get fnAlarm => 'Security';

  @override
  String get settingsSchedulesInfoBodyMain =>
      'Run scenes or devices automatically at a set time, or at sunrise and sunset.';

  @override
  String get settingsSchedulesNoEdit =>
      'This account cannot edit schedules. Ask an administrator.';

  @override
  String get settingsWallPanelHintOn =>
      'Shown as wall panel · invite only with staff';

  @override
  String get settingsWallPanelHintStaff => 'Recommended in public spaces';

  @override
  String get settingsWallPanelHintUser => 'Ask the owner to enable this';

  @override
  String get settingsWallPanelStaffOnlyOff =>
      'Only the owner or installer can turn off wall panel mode.';

  @override
  String get settingsPickTabletLocationFirst => 'Choose tablet location first';

  @override
  String get settingsScreensaver => 'Screensaver';

  @override
  String get settingsScreenOffAfter => 'Screen off after';

  @override
  String get settingsScreenOffSetTimeFirst =>
      'Set a time under Screensaver first.';

  @override
  String get settingsDoorbellInfoBody =>
      'Muting applies to this account on every screen you are signed in on.';

  @override
  String get settingsDoorbellSilent => 'Doorbell muted';

  @override
  String get settingsDoorbellSilentSubtitle =>
      'Muted on every screen of this account';

  @override
  String get settingsDoorbellTestOk =>
      'Test ring sent. Close the app to see the call screen.';

  @override
  String settingsDoorbellTestFail(String error) {
    return 'Test ring failed: $error';
  }

  @override
  String get settingsThemeScheduleLockedInfo =>
      'Here you can only change the time. Name and action (light or dark) are fixed.';

  @override
  String get settingsRunNow => 'Run now';

  @override
  String get settingsNoPermission => 'No permission';

  @override
  String get settingsKioskDisableMessage =>
      'This tablet can then open the Android home screen again. Continue?';

  @override
  String get dashSignOutMessage =>
      'Only for maintenance. You will need to sign in again afterwards.';

  @override
  String get dashManageSystemsHint =>
      'Drag to reorder. Button to show or hide.';

  @override
  String get deviceHalfOpen => 'Half open';

  @override
  String get deviceClosing => ' — closing';

  @override
  String get deviceOpening => ' — opening';

  @override
  String get deviceAuto => 'Automatic';

  @override
  String get systemNoDevicesInSystem => 'No devices in this system.';

  @override
  String get systemNoNotificationsConfigured => 'No notifications configured';

  @override
  String get systemPageNotFound => 'Page not found';

  @override
  String get systemShortcutsAndDevices => 'Shortcuts and devices';

  @override
  String systemOneActiveConfigured(int count) {
    return '1 active · $count configured';
  }

  @override
  String systemNActiveConfigured(int active, int count) {
    return '$active active · $count configured';
  }

  @override
  String get systemOneNotification => '1 notification';

  @override
  String systemNNotifications(int count) {
    return '$count notifications';
  }

  @override
  String get systemNothingOn => 'Nothing on';

  @override
  String get systemOneDeviceOn => '1 device on';

  @override
  String systemNDevicesOn(int count) {
    return '$count devices on';
  }

  @override
  String get systemOneDevice => '1 device';

  @override
  String systemNDevices(int count) {
    return '$count devices';
  }

  @override
  String get actionNext => 'Next';

  @override
  String get scheduleDeleted => 'This schedule has been deleted.';

  @override
  String get scheduleName => 'Name';

  @override
  String get scheduleWhen => 'When';

  @override
  String get scheduleCondition => 'Condition';

  @override
  String get scheduleAction => 'Action';

  @override
  String get scheduleDelete => 'Delete schedule';

  @override
  String get scheduleTime => 'Time';

  @override
  String get scheduleAstro => 'Astro';

  @override
  String get scheduleOffset => 'OFFSET';

  @override
  String get scheduleDays => 'DAYS';

  @override
  String get scheduleLimit => 'LIMIT';

  @override
  String get scheduleAdvanced => 'Advanced';

  @override
  String get scheduleActiveWindow => 'ACTIVE WINDOW';

  @override
  String get scheduleNotBefore => 'Not before';

  @override
  String get scheduleNotAfter => 'Not after';

  @override
  String get scheduleWindowUntil => 'Window until';

  @override
  String get scheduleCatchUp => 'Catch up when enabling';

  @override
  String get confirmTitle => 'Confirm';

  @override
  String get sceneLevel => 'LEVEL';

  @override
  String get scenePositionClosed => 'POSITION (100 = CLOSED)';

  @override
  String get sceneSlats => 'SLATS';

  @override
  String sceneStandN(int n) {
    return 'Level $n';
  }

  @override
  String get sceneIgnore => 'ignore';

  @override
  String get sceneOscillation => 'OSCILLATION';

  @override
  String get sceneNone => 'NONE';

  @override
  String get scenePlay => 'PLAY';

  @override
  String get scenePause => 'PAUSE';

  @override
  String get sceneStop => 'STOP';

  @override
  String get sceneNoFavorite => 'No favorite';

  @override
  String get sceneSetVolume => 'Set volume';

  @override
  String get sceneVolume => 'VOLUME';

  @override
  String get sceneColor => 'Color';

  @override
  String get sceneCwWw => 'CW / WW';

  @override
  String get sceneBrightness => 'Brightness';

  @override
  String get sceneWhiteW => 'White (W)';

  @override
  String get sceneColorTemp => 'Color temperature (warm → cool)';

  @override
  String get sceneGeneral => 'General';

  @override
  String get sceneAddDevices => 'Add devices';

  @override
  String get sceneCurrentState => 'Current state';

  @override
  String get sceneDevicesInScene => 'DEVICES IN THIS SCENE';

  @override
  String get sceneNoDevicesYet => 'No devices yet';

  @override
  String get sceneBuildings => 'Buildings';

  @override
  String get sceneBuildingsHint =>
      'The scene appears in every checked building.';

  @override
  String get pairIntro =>
      'On a signed-in screen (Settings → Link device) ask for a code. Scan the QR or type the code.';

  @override
  String get pairServerLabel => 'Server (home)';

  @override
  String get pairCodeOrLink => 'Pairing code or link';

  @override
  String get pairLoginWithPassword => 'Sign in with password';

  @override
  String get inviteTitle => 'Invite';

  @override
  String inviteFor(String name) {
    return 'Invitation for $name';
  }

  @override
  String get inviteInfoBody =>
      'Valid 48 hours, one-time use. A new invitation cancels the previous one.';

  @override
  String get inviteSms => 'SMS';

  @override
  String get inviteWhatsApp => 'WhatsApp';

  @override
  String get inviteEmail => 'Email';

  @override
  String get inviteCopy => 'Copy';

  @override
  String get inviteCopied => 'Message copied';

  @override
  String get inviteOpenAppFailed => 'Could not open an app; use Copy.';

  @override
  String get inviteAgain => 'Again';

  @override
  String get usersAddUser => 'Add user';

  @override
  String get usersNewUser => 'New user';

  @override
  String get usersUser => 'User';

  @override
  String get usersDisplayName => 'Display name';

  @override
  String get usersRole => 'Role';

  @override
  String get usersInvite => 'Invite';

  @override
  String get usersDelete => 'Delete user';

  @override
  String get usersInstallerHint =>
      'Installer has full access, including technical configuration. This account exists by default; turn the switch off in the list when the installer is done.';

  @override
  String get usersSuperUserHint =>
      'Super user (owner) sees everything in the app except technical configuration. Can create users and co-superusers, and turn off the installer in the list.';

  @override
  String get usersLinkedDevices => 'Linked devices';

  @override
  String get inviteInfoBodyFull =>
      'Send the link to that person. Tapping opens the app or browser and signs them into their account, at home and on the go. If they are next to you, let them scan the QR.\n\nValid 48 hours, one-time use. A new invitation cancels the previous one. Owner or installer only — also from a wall panel.';

  @override
  String get pairDevicesYours => 'Your devices';

  @override
  String get pairDevicesStaffHint =>
      'New phone or tablet? Open Users, choose the person and tap Invite. Only the owner or installer may do that (also from a wall panel).';

  @override
  String get pairDevicesUserHint =>
      'Only the owner or installer can invite a device. Ask them for an invitation for your account. Here you see which devices currently belong to you.';

  @override
  String get passwordChooseTitle => 'Choose a password';

  @override
  String get passwordChooseBody =>
      'This is the first time. The supplied password will no longer work afterwards. Choose at least 8 characters. Keep it safe. Another admin account can change it later. If that fails, reset it on the Archie OS server with docker/wachtwoord.sh.';

  @override
  String get passwordNew => 'New password';

  @override
  String get passwordRepeat => 'Repeat password';

  @override
  String get loginDemo => 'Demo';

  @override
  String versionLabel(String version) {
    return 'Version $version';
  }
}
