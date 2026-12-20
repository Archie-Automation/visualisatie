// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Dutch Flemish (`nl`).
class AppLocalizationsNl extends AppLocalizations {
  AppLocalizationsNl([String locale = 'nl']) : super(locale);

  @override
  String get loginWelcomeTitle => 'Welkom thuis.';

  @override
  String get loginSubtitle => 'Meld u aan om de sfeer over te nemen.';

  @override
  String get loginUserLabel => 'Inlognaam';

  @override
  String get loginPasswordLabel => 'Code';

  @override
  String get loginAction => 'Inloggen';

  @override
  String get loginErrorBadCredentials => 'Onjuiste combinatie';

  @override
  String get loginErrorNetwork =>
      'Geen verbinding met de server. Start de backend (poort 4000) en probeer opnieuw.';

  @override
  String get loginOpen => 'Openen';

  @override
  String get installerLoginTitle => 'Installateursconfiguratie';

  @override
  String get installerLoginDescription =>
      'Log in met een beheerdersaccount om het huis, apparaten en KNX te bewerken.';

  @override
  String get installerLoginAdminOnlyError =>
      'Alleen beheerdersaccounts kunnen inloggen in de installateur-app.';

  @override
  String get actionBack => 'Terug';

  @override
  String get actionSave => 'Opslaan';

  @override
  String get actionDone => 'Klaar';

  @override
  String get actionCancel => 'Annuleren';

  @override
  String get actionDelete => 'Verwijderen';

  @override
  String get actionRetry => 'Opnieuw';

  @override
  String get actionOpen => 'Openen';

  @override
  String get actionClose => 'Sluiten';

  @override
  String get actionSignOut => 'Afmelden';

  @override
  String get actionContinue => 'Verder';

  @override
  String get actionRefresh => 'Vernieuwen';

  @override
  String get actionUpdate => 'Bijwerken';

  @override
  String get actionInstall => 'Installeren';

  @override
  String get actionDisconnect => 'Ontkoppelen';

  @override
  String get actionEdit => 'Bewerken';

  @override
  String get actionAdd => 'Toevoegen';

  @override
  String get actionStart => 'Starten';

  @override
  String get actionStop => 'Stoppen';

  @override
  String get actionYes => 'Ja';

  @override
  String get actionNo => 'Nee';

  @override
  String get actionReady => 'Gereed';

  @override
  String get actionSend => 'Versturen';

  @override
  String get commonOn => 'Aan';

  @override
  String get commonOff => 'Uit';

  @override
  String get commonOffline => 'Offline';

  @override
  String get mediaStopped => 'Gestopt';

  @override
  String get mediaPaused => 'Gepauzeerd';

  @override
  String get mediaStarting => 'Starten…';

  @override
  String get colorTemperature => 'Kleurtemperatuur';

  @override
  String get commonAuto => 'Auto';

  @override
  String get commonNone => 'Geen';

  @override
  String get commonUnknown => 'Onbekend';

  @override
  String get commonError => 'Fout';

  @override
  String get commonLoading => 'Laden…';

  @override
  String commonFailed(String error) {
    return 'Mislukt: $error';
  }

  @override
  String commonSaveFailed(String error) {
    return 'Opslaan mislukt: $error';
  }

  @override
  String commonLoadFailed(String error) {
    return 'Kon niet laden: $error';
  }

  @override
  String get greetingNight => 'Goedenacht';

  @override
  String get greetingMorning => 'Goedemorgen';

  @override
  String get greetingAfternoon => 'Goedemiddag';

  @override
  String get greetingEvening => 'Goedenavond';

  @override
  String get dashRooms => 'RUIMTES';

  @override
  String get dashScenes => 'SCENES';

  @override
  String get dashSystems => 'SYSTEMEN';

  @override
  String get dashFavorites => 'Favorieten';

  @override
  String get dashAlarm => 'Alarm';

  @override
  String get dashEnergy => 'Energie';

  @override
  String get dashCharts => 'Grafieken';

  @override
  String get dashNoCharts => 'Geen grafieken';

  @override
  String get dashNoChartsYet => 'Nog geen grafieken voor dit account.';

  @override
  String get systemFavoritesSubtitle => 'Snelkoppelingen en apparaten';

  @override
  String get systemNoFavoritesHint =>
      'Nog geen favorieten.\nSter een apparaat of functiegroep in een kamer.';

  @override
  String get dashNoScenesInBuilding => 'Geen scenes in dit gebouw';

  @override
  String get dashNoSystemsInBuilding => 'Geen systemen in dit gebouw';

  @override
  String get dashNoDevices => 'Geen apparaten.';

  @override
  String get dashReorderBuildings => 'Gebouwen rangschikken';

  @override
  String get dashReorderFloors => 'Verdiepingen rangschikken';

  @override
  String get dashReorderScenes => 'Scenes rangschikken';

  @override
  String get dashReorderRooms => 'Kamers rangschikken';

  @override
  String get dashManageSystems => 'Systemen beheren';

  @override
  String get dashSignOutConfirm => 'Afmelden op dit paneel?';

  @override
  String get dashNoServerConnection =>
      'Geen verbinding met de server. Opnieuw verbinden…';

  @override
  String get dashTechConfig => 'Technische configuratie';

  @override
  String get dashLightingActive => 'Verlichting aan';

  @override
  String get dashHeaterActive => 'Heater aan';

  @override
  String get dashFireplaceActive => 'Openhaard aan';

  @override
  String get dashAcActive => 'Airco aan';

  @override
  String get dashMusicPlaying => 'Muziek speelt';

  @override
  String get settingsTitle => 'Instellingen';

  @override
  String get settingsHouses => 'Woningen';

  @override
  String get settingsHousesSubtitleSwitch => 'Wisselen tussen servers';

  @override
  String get settingsAppearanceMenuTitle => 'Weergave';

  @override
  String get settingsAppearanceMenuSubtitle =>
      'Licht, donker of automatisch · taal';

  @override
  String get settingsAppearanceSection => 'WEERGAVE';

  @override
  String settingsAppearanceInfo(String autoHint) {
    return 'Kies licht, donker of automatisch.\n\n$autoHint';
  }

  @override
  String get settingsAppearanceAutoHintOn =>
      'Auto wisselt volgens de licht- en donkertijden hieronder.';

  @override
  String get settingsAppearanceAutoHintOff =>
      'Licht of donker blijft vast tot je Auto kiest.';

  @override
  String get settingsThemeLight => 'Licht';

  @override
  String get settingsThemeDark => 'Donker';

  @override
  String get settingsThemeAuto => 'Auto';

  @override
  String get settingsLanguageTitle => 'Taal';

  @override
  String get settingsLanguageInfo =>
      'Kies Nederlands of Engels voor Archie Home. Systeem volgt de taal van het apparaat als die NL of EN is.';

  @override
  String get settingsLanguageSystem => 'Systeem';

  @override
  String get settingsLanguageDutch => 'Nederlands';

  @override
  String get settingsLanguageEnglish => 'Engels';

  @override
  String get settingsDoorbell => 'Deurbel';

  @override
  String get settingsDoorbellSubtitle => 'Stilzetten voor dit account';

  @override
  String get settingsAutomation => 'Automatisering';

  @override
  String get settingsAutomationSubtitle => 'Tijdschema\'s en optioneel logica';

  @override
  String get settingsDevices => 'Apparaten';

  @override
  String get settingsDevicesSubtitleStaff =>
      'Jouw sessies · uitnodigen via Gebruikers';

  @override
  String get settingsDevicesSubtitleUser => 'Jouw gekoppelde schermen';

  @override
  String get settingsScreenClean => 'Scherm schoonmaken';

  @override
  String get settingsScreenCleanSubtitle =>
      '20 seconden geen reactie op aanraken';

  @override
  String get settingsWallTablet => 'Wandtablet';

  @override
  String get settingsWallTabletSubtitle => 'Alleen dit scherm';

  @override
  String get settingsSpotify => 'Spotify';

  @override
  String get settingsSpotifySubtitle => 'Account voor dit huis';

  @override
  String get settingsKnxScenes => 'KNX-scenes';

  @override
  String get settingsKnxScenesSubtitle =>
      'Waarden van KNX-scenes zelf bijstellen';

  @override
  String get settingsUsers => 'Gebruikers';

  @override
  String get settingsUsersSubtitleInstaller => 'Accounts, rollen en toegang';

  @override
  String get settingsUsersSubtitleAdmin =>
      'Accounts, toegang, installer blokkeren';

  @override
  String settingsSignedInAs(String user, String role) {
    return 'Ingelogd als $user · $role';
  }

  @override
  String get settingsSchedulesSection => 'TIJDSCHEMA\'S';

  @override
  String get settingsSchedulesInfoTitle => 'Tijdschema\'s';

  @override
  String get settingsSchedulesInfoBody =>
      'Voer acties uit op een vast tijdstip of bij zonsopkomst/ondergang. Optionele logica kan voorwaarden combineren.';

  @override
  String settingsSchedulesLoadFailed(String error) {
    return 'Kon tijdschema\'s niet laden: $error';
  }

  @override
  String settingsScheduleStarted(String name) {
    return '$name gestart';
  }

  @override
  String get settingsWallPanelSection => 'WANDPANEEL';

  @override
  String get settingsWallPanelSubtitle => 'Dit scherm in de apparatenlijst';

  @override
  String get settingsWallPanelInfoTitle => 'Wandpaneel-modus';

  @override
  String get settingsWallPanelInfoBody =>
      'Zet dit aan op een tablet aan de muur. Het apparaat wordt als wandpaneel getoond in de sessielijst.\n\nUitnodigen van telefoons: alleen met eigenaar- of installer-login. Een gewone user op dit scherm kan dat niet.\n\nUitzetten mag alleen de eigenaar of installer.';

  @override
  String get settingsWallPanelToggle => 'Dit is een wandpaneel';

  @override
  String get settingsWallTabletSection => 'WANDTABLET';

  @override
  String get settingsWallTabletInfoTitle => 'Wandtablet';

  @override
  String get settingsWallTabletInfoBody =>
      'Deze instellingen gelden alleen voor dit apparaat. Op telefoon of in de browser hebben ze geen effect op het wandtablet.\n\nNa inactiviteit gaat dit scherm terug naar home, daarna een screensaver met klok. Op een slaapkamer kun je standby aanzetten: dan gaat het scherm uit, backlight uit.\n\nKoppel de locatie waar dit tablet hangt. Optioneel toont de screensaver de temperatuur van een ruimte. Buitentemperatuur alleen als in Technische configuratie → KNX → Weergave op bus een buitentemp-GA staat.\n\nZet screensaver uit als de muziekspeler van die ruimte fullscreen open staat.';

  @override
  String settingsWallTabletLoadFailed(String error) {
    return 'Wandtablet-instellingen: $error';
  }

  @override
  String get settingsIdleScreensaver => 'Inactiviteit & screensaver';

  @override
  String get settingsNoScreensaverMedia =>
      'Geen screensaver bij open media-speler';

  @override
  String get settingsTabletLocation => 'Locatie tablet';

  @override
  String get settingsNotLinked => 'Niet gekoppeld';

  @override
  String get settingsReturnHome => 'Terug naar beginscherm';

  @override
  String get settingsScreenOffInstead => 'Scherm uit in plaats van screensaver';

  @override
  String get settingsScreenOffInfoTitle => 'Scherm uit';

  @override
  String get settingsScreenOffInfoBody =>
      'Backlight uit. Aanraken zet het scherm weer aan.';

  @override
  String get settingsTempOnScreensaver => 'Temperatuur op screensaver';

  @override
  String get settingsRoom => 'Ruimte';

  @override
  String get settingsOutdoorTemp => 'Buitentemperatuur';

  @override
  String get settingsNoTemperature => 'Geen temperatuur';

  @override
  String get settingsAlarmBeepSection => 'ALARM-PIEP';

  @override
  String get settingsAlarmBeepInfoTitle => 'Alarm-piep';

  @override
  String get settingsAlarmBeepInfoBody =>
      'Volume van inloop, uitloop en arm-tonen op dit paneel. Per tablet in te stellen — handig zonder aparte sirene.';

  @override
  String get settingsAlarmBeepVolume => 'Volume op dit scherm';

  @override
  String get settingsDoorbellSection => 'DEURBEL';

  @override
  String get settingsKiosk => 'Kioskmodus';

  @override
  String get settingsKioskDisableConfirm => 'Kioskmodus uitzetten?';

  @override
  String get settingsSpotifySection => 'SPOTIFY';

  @override
  String get settingsSpotifyInfoBody =>
      'Eén keer inloggen voor dit huis — daarna werkt Spotify op elk paneel.\n\nMaak eenmalig een gratis app op developer.spotify.com. Plak Client ID en Client Secret hier, en de Redirect URI exact in die Spotify-app.\n\nEerste keer toont de browser een certificaatwaarschuwing. Kies Geavanceerd → Doorgaan tot je “Certificaat OK” ziet, daarna Verbind Spotify.';

  @override
  String get settingsSpotifyAllowCert => 'Certificaat toestaan';

  @override
  String get settingsSpotifyConnect => 'Verbind Spotify';

  @override
  String get settingsSpotifyEditData => 'Gegevens wijzigen';

  @override
  String get settingsSpotifyConnectTitle => 'Spotify verbinden';

  @override
  String settingsSpotifyConnectFailed(String error) {
    return 'Spotify verbinden niet mogelijk: $error';
  }

  @override
  String get settingsSpotifyCallbackUrl =>
      'Callback-URL (als de pagina niet laadt)';

  @override
  String get settingsSpotifySendUrl => 'URL versturen';

  @override
  String get settingsSpotifyUriCopied => 'Redirect URI gekopieerd';

  @override
  String get settingsSpotifyClientId => 'Client ID';

  @override
  String get settingsSpotifyClientSecret => 'Client Secret';

  @override
  String get roleInstaller => 'Installer';

  @override
  String get roleSuperUser => 'Super user';

  @override
  String get roleUser => 'Gebruiker';

  @override
  String get roleGuest => 'Gast';

  @override
  String get alarmTitle => 'Alarm';

  @override
  String get alarmPresent => 'Aanwezig';

  @override
  String get alarmAway => 'Afwezig';

  @override
  String get alarmDisarm => 'Uitschakelen';

  @override
  String get alarmArmAnyway => 'Toch inschakelen';

  @override
  String get alarmClear => 'Alarm wissen';

  @override
  String get alarmPrevPartition => 'Vorige partitie';

  @override
  String get alarmNextPartition => 'Volgende partitie';

  @override
  String get alarmFire => 'Brand!';

  @override
  String get alarmBurglary => 'Inbraak!';

  @override
  String get alarmEntry => 'Inloop!';

  @override
  String get alarmExit => 'Uitloop';

  @override
  String get alarmOn => 'Aan';

  @override
  String get alarmOff => 'Uit';

  @override
  String get roomScenes => 'SCENES';

  @override
  String get systemFavorites => 'Favorieten';

  @override
  String get systemNoFavoritesYet => 'Nog geen favorieten';

  @override
  String get systemNoDevicesYet => 'Nog geen apparaten';

  @override
  String get systemNotifications => 'Meldingen';

  @override
  String get deviceOpen => 'Open';

  @override
  String get deviceStop => 'Stop';

  @override
  String get deviceClose => 'Dicht';

  @override
  String get deviceSlats => 'Lamellen';

  @override
  String get deviceMode => 'MODUS';

  @override
  String get deviceFan => 'VENTILATOR';

  @override
  String get deviceLevel => 'STAND';

  @override
  String get deviceBoost => 'Boost';

  @override
  String get deviceAbsent => 'Afwezig';

  @override
  String get devicePresent => 'Aanwezig';

  @override
  String get deviceSetpoint => 'SETPOINT';

  @override
  String get deviceOn => 'AAN';

  @override
  String get deviceOff => 'UIT';

  @override
  String get sceneEditorTitle => 'Scene';

  @override
  String get sceneEditorNew => 'Nieuwe scene';

  @override
  String get sceneEditorName => 'Naam';

  @override
  String get sceneEditorIcon => 'Icoon';

  @override
  String get sceneEditorDevices => 'Apparaten';

  @override
  String get sceneEditorEmpty => 'Nog geen apparaten in deze scene';

  @override
  String get sceneEditorSave => 'Scene opslaan';

  @override
  String sceneRunFailed(String error) {
    return 'Scene mislukt: $error';
  }

  @override
  String get intercomAnswer => 'OPNEMEN';

  @override
  String get intercomHangUp => 'OPHANGEN';

  @override
  String get intercomHungUp => 'OPGEHANGEN';

  @override
  String get intercomBusy => 'BEZET';

  @override
  String get intercomDoorOpen => 'Deur open';

  @override
  String get intercomMute => 'Mute';

  @override
  String get intercomUnmute => 'Unmute';

  @override
  String get energyTitle => 'Energie';

  @override
  String get energyPower => 'Vermogen';

  @override
  String get energyToday => 'Vandaag';

  @override
  String get energyMonth => 'Deze maand';

  @override
  String get energyImport => 'Import';

  @override
  String get energyExport => 'Export';

  @override
  String get energySolar => 'Zon';

  @override
  String get energyBattery => 'Batterij';

  @override
  String get energyGrid => 'Net';

  @override
  String get pairTitle => 'Apparaat koppelen';

  @override
  String get pairCodeLabel => 'Code';

  @override
  String get pairSubmit => 'Koppelen';

  @override
  String get pairInvalid => 'Ongeldige of verlopen code';

  @override
  String get passwordChangeTitle => 'Code wijzigen';

  @override
  String get passwordChangeCurrent => 'Huidige code';

  @override
  String get passwordChangeNew => 'Nieuwe code';

  @override
  String get passwordChangeConfirm => 'Bevestig nieuwe code';

  @override
  String get bannerNoServer =>
      'Geen verbinding met de server. Opnieuw verbinden…';

  @override
  String get bannerUpdateAvailable => 'Update beschikbaar';

  @override
  String get bannerUpdateAction => 'Bijwerken';

  @override
  String bannerDownloadingApp(String mb) {
    return 'App downloaden… $mb MB. Bevestig daarna Installeren op het tablet.';
  }

  @override
  String get bannerUpdateDuration => 'Bijwerken duurt meestal 1–3 minuten.';

  @override
  String get bannerKnxSabotage => 'KNX-sabotage gedetecteerd';

  @override
  String get sabotageShort => 'Sabotage';

  @override
  String get confirmGenericTitle => 'Bevestigen';

  @override
  String get camerasTitle => 'Camera\'s';

  @override
  String get camerasEmpty => 'Geen camera\'s';

  @override
  String get camerasLive => 'LIVE';

  @override
  String get wtwTitle => 'WTW';

  @override
  String get wtwPickTypeHint => 'Kies het WTW-type in de installer';

  @override
  String get wtwConfigMissing => 'WTW-config ontbreekt';

  @override
  String get astroSunrise => 'Opkomst';

  @override
  String get astroSunset => 'Ondergang';

  @override
  String get scheduleWait => 'Wachttijd';

  @override
  String get fnLighting => 'Verlichting';

  @override
  String get fnSwitching => 'Schakelen';

  @override
  String get fnClimate => 'Klimaat';

  @override
  String get fnShading => 'Zonwering';

  @override
  String get fnVentilation => 'Ventilatie';

  @override
  String get fnFireplace => 'Openhaard';

  @override
  String get fnCameras => 'Camera\'s';

  @override
  String get fnIntercom => 'Intercom';

  @override
  String get fnAudio => 'Audio';

  @override
  String get fnNotifications => 'Meldingen';

  @override
  String get fnMisc => 'Diverse';

  @override
  String get fnAlarm => 'Alarm';

  @override
  String get settingsSchedulesInfoBodyMain =>
      'Laat scenes of apparaten automatisch lopen op een tijdstip, of bij zonsopkomst en zonsondergang.';

  @override
  String get settingsSchedulesNoEdit =>
      'Met dit account mag u geen tijdschema\'s wijzigen. Vraag een beheerder.';

  @override
  String get settingsWallPanelHintOn =>
      'Getoond als wandpaneel · uitnodigen alleen met staff';

  @override
  String get settingsWallPanelHintStaff => 'Aanbevolen in openbare ruimtes';

  @override
  String get settingsWallPanelHintUser => 'Vraag de eigenaar dit aan te zetten';

  @override
  String get settingsWallPanelStaffOnlyOff =>
      'Alleen de eigenaar of installer kan wandpaneel-modus uitzetten.';

  @override
  String get settingsPickTabletLocationFirst => 'Eerst locatie tablet kiezen';

  @override
  String get settingsScreensaver => 'Screensaver';

  @override
  String get settingsScreenOffAfter => 'Scherm uit na';

  @override
  String get settingsScreenOffSetTimeFirst =>
      'Zet eerst een tijd bij Screensaver.';

  @override
  String get settingsDoorbellInfoBody =>
      'Stilzetten geldt voor dit account, op elk scherm waarop je bent ingelogd.';

  @override
  String get settingsDoorbellSilent => 'Deurbel stil';

  @override
  String get settingsDoorbellSilentSubtitle =>
      'Stil op elk scherm van dit account';

  @override
  String get settingsDoorbellTestOk =>
      'Testbel verstuurd. Sluit de app om het belscherm te zien.';

  @override
  String settingsDoorbellTestFail(String error) {
    return 'Testbel mislukt: $error';
  }

  @override
  String get settingsThemeScheduleLockedInfo =>
      'Hier kun je alleen het tijdstip aanpassen. Naam en actie (licht of donker) staan vast.';

  @override
  String get settingsRunNow => 'Nu uitvoeren';

  @override
  String get settingsNoPermission => 'Geen rechten';

  @override
  String get settingsKioskDisableMessage =>
      'Dit tablet kan dan weer de Android-home openen. Doorgaan?';

  @override
  String get dashSignOutMessage =>
      'Alleen doen bij onderhoud. Daarna moet opnieuw worden ingelogd.';

  @override
  String get dashManageSystemsHint =>
      'Sleep om te rangschikken. Knop om te tonen of verbergen.';

  @override
  String get deviceHalfOpen => 'Half open';

  @override
  String get deviceClosing => ' — sluit';

  @override
  String get deviceOpening => ' — opent';

  @override
  String get deviceAuto => 'Automatisch';

  @override
  String get systemNoDevicesInSystem => 'Geen apparaten in dit systeem.';

  @override
  String get systemNoNotificationsConfigured => 'Geen meldingen geconfigureerd';

  @override
  String get systemPageNotFound => 'Pagina niet gevonden';

  @override
  String get systemShortcutsAndDevices => 'Snelkoppelingen en apparaten';

  @override
  String systemOneActiveConfigured(int count) {
    return '1 actief · $count geconfigureerd';
  }

  @override
  String systemNActiveConfigured(int active, int count) {
    return '$active actief · $count geconfigureerd';
  }

  @override
  String get systemOneNotification => '1 melding';

  @override
  String systemNNotifications(int count) {
    return '$count meldingen';
  }

  @override
  String get systemNothingOn => 'Niets aan';

  @override
  String get systemOneDeviceOn => '1 apparaat aan';

  @override
  String systemNDevicesOn(int count) {
    return '$count apparaten aan';
  }

  @override
  String get systemOneDevice => '1 apparaat';

  @override
  String systemNDevices(int count) {
    return '$count apparaten';
  }

  @override
  String get actionNext => 'Volgende';

  @override
  String get scheduleDeleted => 'Dit tijdschema is verwijderd.';

  @override
  String get scheduleName => 'Naam';

  @override
  String get scheduleWhen => 'Wanneer';

  @override
  String get scheduleCondition => 'Voorwaarde';

  @override
  String get scheduleAction => 'Actie';

  @override
  String get scheduleDelete => 'Tijdschema verwijderen';

  @override
  String get scheduleTime => 'Tijd';

  @override
  String get scheduleAstro => 'Astro';

  @override
  String get scheduleOffset => 'VERSCHUIVING';

  @override
  String get scheduleDays => 'DAGEN';

  @override
  String get scheduleLimit => 'BEGRENZING';

  @override
  String get scheduleAdvanced => 'Geavanceerd';

  @override
  String get scheduleActiveWindow => 'ACTIEF VENSTER';

  @override
  String get scheduleNotBefore => 'Niet voor';

  @override
  String get scheduleNotAfter => 'Niet na';

  @override
  String get scheduleWindowUntil => 'Venster tot';

  @override
  String get scheduleCatchUp => 'Inhalen bij aanzetten';

  @override
  String get confirmTitle => 'Bevestigen';

  @override
  String get sceneLevel => 'NIVEAU';

  @override
  String get scenePositionClosed => 'POSITIE (100 = DICHT)';

  @override
  String get sceneSlats => 'LAMELLEN';

  @override
  String sceneStandN(int n) {
    return 'Stand $n';
  }

  @override
  String get sceneIgnore => 'negeren';

  @override
  String get sceneOscillation => 'OSCILLATIE';

  @override
  String get sceneNone => 'GEEN';

  @override
  String get scenePlay => 'SPELEN';

  @override
  String get scenePause => 'PAUZE';

  @override
  String get sceneStop => 'STOP';

  @override
  String get sceneNoFavorite => 'Geen favoriet';

  @override
  String get sceneSetVolume => 'Volume instellen';

  @override
  String get sceneVolume => 'VOLUME';

  @override
  String get sceneColor => 'Kleur';

  @override
  String get sceneCwWw => 'CW / WW';

  @override
  String get sceneBrightness => 'Helderheid';

  @override
  String get sceneWhiteW => 'Wit (W)';

  @override
  String get sceneColorTemp => 'Kleurtemperatuur (warm → koud)';

  @override
  String get sceneGeneral => 'Algemeen';

  @override
  String get sceneAddDevices => 'Apparaten toevoegen';

  @override
  String get sceneCurrentState => 'Huidige stand';

  @override
  String get sceneDevicesInScene => 'APPARATEN IN DEZE SCENE';

  @override
  String get sceneNoDevicesYet => 'Nog geen apparaten';

  @override
  String get sceneBuildings => 'Gebouwen';

  @override
  String get sceneBuildingsHint =>
      'De scene verschijnt in elk aangevinkt gebouw.';

  @override
  String get pairIntro =>
      'Vraag op een ingelogd scherm (Instellingen → Apparaat koppelen) een code. Scan de QR of typ de code.';

  @override
  String get pairServerLabel => 'Server (thuis)';

  @override
  String get pairCodeOrLink => 'Koppelcode of link';

  @override
  String get pairLoginWithPassword => 'Inloggen met wachtwoord';

  @override
  String get inviteTitle => 'Uitnodigen';

  @override
  String inviteFor(String name) {
    return 'Uitnodiging voor $name';
  }

  @override
  String get inviteInfoBody =>
      'Geldig 48 uur, eenmalig. Een nieuwe uitnodiging trekt de vorige in.';

  @override
  String get inviteSms => 'Sms';

  @override
  String get inviteWhatsApp => 'WhatsApp';

  @override
  String get inviteEmail => 'E-mail';

  @override
  String get inviteCopy => 'Kopiëren';

  @override
  String get inviteCopied => 'Bericht gekopieerd';

  @override
  String get inviteOpenAppFailed => 'Kon geen app openen; gebruik Kopiëren.';

  @override
  String get inviteAgain => 'Opnieuw';

  @override
  String get usersAddUser => 'Gebruiker toevoegen';

  @override
  String get usersNewUser => 'Nieuwe gebruiker';

  @override
  String get usersUser => 'Gebruiker';

  @override
  String get usersDisplayName => 'Weergavenaam';

  @override
  String get usersRole => 'Rol';

  @override
  String get usersInvite => 'Uitnodigen';

  @override
  String get usersDelete => 'Gebruiker verwijderen';

  @override
  String get usersInstallerHint =>
      'Installer heeft alle toegang, inclusief technische configuratie. Dit account bestaat standaard; zet de schakelaar in de lijst uit als de installer klaar is.';

  @override
  String get usersSuperUserHint =>
      'Super user (eigenaar) ziet alles in de app, behalve technische configuratie. Kan gebruikers en mede-superusers aanmaken, en de installer in de lijst uitzetten.';

  @override
  String get usersLinkedDevices => 'Gekoppelde apparaten';

  @override
  String get inviteInfoBodyFull =>
      'Stuur de link naar die persoon. Tikken opent de app of browser en logt in op hun account, thuis en onderweg. Staat diegene naast je, laat dan de QR scannen.\n\nGeldig 48 uur, eenmalig. Een nieuwe uitnodiging trekt de vorige in. Alleen eigenaar of installer — ook vanaf een wandpaneel.';

  @override
  String get pairDevicesYours => 'Jouw apparaten';

  @override
  String get pairDevicesStaffHint =>
      'Nieuwe telefoon of tablet? Open Gebruikers, kies de persoon en tik op Uitnodigen. Alleen de eigenaar of installer mag dat (ook vanaf een wandpaneel).';

  @override
  String get pairDevicesUserHint =>
      'Alleen de eigenaar of installer kan een apparaat uitnodigen. Vraag hen om een uitnodiging voor jouw account. Hier zie je welke apparaten nu bij jou horen.';

  @override
  String get passwordChooseTitle => 'Kies een wachtwoord';

  @override
  String get passwordChooseBody =>
      'Dit is de eerste keer. Het meegeleverde wachtwoord werkt daarna niet meer. Kies minstens 8 tekens. Bewaar het. Een ander beheeraccount kan het later wijzigen. Lukt dat niet, dan zet je het op de Archie OS server met docker/wachtwoord.sh.';

  @override
  String get passwordNew => 'Nieuw wachtwoord';

  @override
  String get passwordRepeat => 'Herhaal wachtwoord';

  @override
  String get loginDemo => 'Demo';

  @override
  String versionLabel(String version) {
    return 'Versie $version';
  }
}
