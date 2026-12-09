Future<void> alarmDelayPrepare() async {}

void alarmDelaySetVolume(double volume) {}

/// Satel inloop: 2 korte piepen per seconde.
Future<void> alarmDelayEntry() async {}

/// Satel uitloop (>10 s): 1 lange piep elke 3 s.
Future<void> alarmDelayExitSlow() async {}

/// Satel uitloop laatste 10 s: snelle korte piepen.
Future<void> alarmDelayExitFast() async {}

Future<void> alarmDelayDouble() async {}

Future<void> alarmDelayTriple() async {}

Future<void> alarmDelayArmed() async {}

void alarmDelayStop() {}
