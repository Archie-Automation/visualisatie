// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:convert';
import 'dart:js' as js;

import 'package:flutter/services.dart';

const _entryAsset = 'assets/sounds/alarm_delay_entry.mp3';
const _slowAsset = 'assets/sounds/alarm_delay_slow.mp3';
const _fastAsset = 'assets/sounds/alarm_delay_fast.mp3';
const _doubleAsset = 'assets/sounds/alarm_ack_double.mp3';
const _tripleAsset = 'assets/sounds/alarm_ack_triple.mp3';
const _armedAsset = 'assets/sounds/alarm_armed_tone.mp3';

String? _entryUrl;
String? _slowUrl;
String? _fastUrl;
String? _doubleUrl;
String? _tripleUrl;
String? _armedUrl;
Future<void>? _loading;

double _volume = 0.55;

void alarmDelaySetVolume(double volume) {
  _volume = volume.clamp(0.0, 1.0);
}

Future<void> alarmDelayPrepare() {
  return _loading ??= _load();
}

Future<void> alarmDelayEntry() async {
  await alarmDelayPrepare();
  final url = _entryUrl;
  if (url == null) return;
  _play(url, loop: true);
}

Future<void> alarmDelayExitSlow() async {
  await alarmDelayPrepare();
  final url = _slowUrl;
  if (url == null) return;
  _play(url, loop: true);
}

Future<void> alarmDelayExitFast() async {
  await alarmDelayPrepare();
  final url = _fastUrl;
  if (url == null) return;
  _play(url, loop: true);
}

Future<void> alarmDelayDouble() async {
  await alarmDelayPrepare();
  final url = _doubleUrl;
  if (url == null) return;
  _play(url, loop: false);
}

Future<void> alarmDelayTriple() async {
  await alarmDelayPrepare();
  final url = _tripleUrl;
  if (url == null) return;
  _play(url, loop: false);
}

Future<void> alarmDelayArmed() async {
  await alarmDelayPrepare();
  final url = _armedUrl;
  if (url == null) return;
  _play(url, loop: false);
}

void alarmDelayStop() {
  js.context.callMethod('eval', [
    '''
(function(){
  var slot = window.__archieAlarm;
  if (!slot || !slot.a) return;
  try { slot.a.pause(); } catch (e) {}
  slot.a.src = '';
  slot.a = null;
})()
''',
  ]);
}

Future<void> _load() async {
  final entry = await rootBundle.load(_entryAsset);
  final slow = await rootBundle.load(_slowAsset);
  final fast = await rootBundle.load(_fastAsset);
  final doubleBeep = await rootBundle.load(_doubleAsset);
  final tripleBeep = await rootBundle.load(_tripleAsset);
  final armed = await rootBundle.load(_armedAsset);
  _entryUrl = _blobUrl(entry);
  _slowUrl = _blobUrl(slow);
  _fastUrl = _blobUrl(fast);
  _doubleUrl = _blobUrl(doubleBeep);
  _tripleUrl = _blobUrl(tripleBeep);
  _armedUrl = _blobUrl(armed);
}

String _blobUrl(ByteData data) {
  final bytes = data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );
  final b64 = base64Encode(bytes);
  final url = js.context.callMethod('eval', [
    '''
(function(){
  var bin = atob("$b64");
  var arr = new Uint8Array(bin.length);
  for (var i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
  return URL.createObjectURL(new Blob([arr], {type: "audio/mpeg"}));
})()
''',
  ]);
  return url as String;
}

void _play(String url, {required bool loop}) {
  final loopJs = loop ? 'true' : 'false';
  js.context.callMethod('eval', [
    '''
(function(){
  var slot = window.__archieAlarm = window.__archieAlarm || {};
  if (slot.a) {
    try { slot.a.pause(); } catch (e) {}
    slot.a.src = "";
  }
  var a = new Audio("$url");
  a.loop = $loopJs;
  a.volume = ${_volume.clamp(0.0, 1.0)};
  slot.a = a;
  var p = a.play();
  if (p && p.catch) p.catch(function(){});
})()
''',
  ]);
}
