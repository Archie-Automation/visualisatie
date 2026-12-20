import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'api.dart';

const _installChannel = MethodChannel('archie_os/apk_install');

/// Whether this build can offer in-app APK install from the Archie OS server proxy.
bool get supportsAndroidApkUpdate =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// pubspec version baked into the APK (`versionName` + `versionCode`).
/// Independent of `--dart-define=APP_VERSION`; `dev` dart-defines still update.
Future<String?> readInstalledAndroidVersion() async {
  if (!supportsAndroidApkUpdate) return null;
  try {
    final raw = await _installChannel.invokeMethod<dynamic>('appVersion');
    if (raw is! Map) return null;
    final name = '${raw['versionName'] ?? ''}'.trim();
    final codeRaw = raw['versionCode'];
    final code = codeRaw is num ? codeRaw.toInt() : int.tryParse('$codeRaw');
    if (name.contains('+')) return name;
    if (name.isEmpty) {
      return code != null ? '0.0.0+$code' : null;
    }
    if (code == null) return name;
    return '$name+$code';
  } catch (_) {
    return null;
  }
}

class AndroidApkInstallResult {
  const AndroidApkInstallResult._(this.ok, {this.error});

  final bool ok;
  final String? error;

  factory AndroidApkInstallResult.success() =>
      const AndroidApkInstallResult._(true);

  factory AndroidApkInstallResult.fail(String error) =>
      AndroidApkInstallResult._(false, error: error);
}

/// Download latest APK via the backend (`/api/app/android.apk`) and open the
/// system package installer. User must confirm the Android install prompt.
Future<AndroidApkInstallResult> downloadAndInstallAndroidApk({
  void Function(double progress)? onProgress,
  void Function(int received, int total)? onBytes,
  String? fileName,
  String? token,
}) async {
  if (!supportsAndroidApkUpdate) {
    return AndroidApkInstallResult.fail('not_android');
  }

  final installPerm = await Permission.requestInstallPackages.request();
  if (!installPerm.isGranted) {
    // Open settings so the user can allow "install unknown apps".
    await openAppSettings();
    return AndroidApkInstallResult.fail('install_permission_denied');
  }

  final uri = Uri.parse('$apiBase/api/app/android.apk');
  // Default HttpClient idleTimeout is 15s. GitHub-via-Archie OS server often needs longer
  // before the first header — that was "Connection closed before full header".
  final io = HttpClient()
    ..connectionTimeout = const Duration(seconds: 45)
    ..idleTimeout = const Duration(minutes: 2);
  final client = IOClient(io);
  try {
    http.StreamedResponse? response;
    Object? lastErr;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final request = http.Request('GET', uri);
        if (token != null && token.isNotEmpty) {
          request.headers['authorization'] = 'Bearer $token';
        }
        response = await client.send(request).timeout(
              const Duration(minutes: 3),
            );
        lastErr = null;
        break;
      } catch (e) {
        lastErr = e;
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }
    }
    if (response == null) {
      if (lastErr is TimeoutException) {
        return AndroidApkInstallResult.fail('download_stalled');
      }
      return AndroidApkInstallResult.fail('$lastErr');
    }
    if (response.statusCode != 200) {
      return AndroidApkInstallResult.fail(
        'download_http_${response.statusCode}',
      );
    }

    final total = response.contentLength ?? 0;
    final dir = await getTemporaryDirectory();
    // Altijd een nieuw pad. Android onthoudt de versionCode van een APK-pad
    // en bleef daardoor een ouder bestand zien na een nieuwe download.
    final stem = p.basenameWithoutExtension(
      (fileName == null || fileName.trim().isEmpty)
          ? 'archie-os.apk'
          : p.basename(fileName),
    );
    final safeName = '$stem-${DateTime.now().millisecondsSinceEpoch}.apk';
    final file = File(p.join(dir.path, safeName));
    final sink = file.openWrite();
    var received = 0;
    var stalled = false;
    try {
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 45))) {
        sink.add(chunk);
        received += chunk.length;
        onBytes?.call(received, total);
        if (total > 0 && onProgress != null) {
          onProgress(received / total);
        }
      }
      await sink.flush();
    } on TimeoutException {
      stalled = true;
    } finally {
      await sink.close();
    }
    if (stalled) {
      try {
        await file.delete();
      } catch (_) {}
      return AndroidApkInstallResult.fail('download_stalled');
    }

    if (received < 1024) {
      try {
        await file.delete();
      } catch (_) {}
      return AndroidApkInstallResult.fail('apk_too_small');
    }

    onProgress?.call(1);
    try {
      await _installChannel.invokeMethod<dynamic>(
        'installApk',
        {'path': file.path},
      );
      return AndroidApkInstallResult.success();
    } on PlatformException catch (e) {
      return AndroidApkInstallResult.fail(e.code);
    }
  } catch (e) {
    return AndroidApkInstallResult.fail(e.toString());
  } finally {
    client.close();
  }
}
