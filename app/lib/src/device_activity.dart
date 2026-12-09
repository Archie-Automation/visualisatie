import 'fireplace_status.dart';
import 'fireplace_virtual.dart';
import 'media_api.dart';
import 'models.dart';
import 'system_category.dart';

bool _busBoolOn(Map<String, dynamic> busValues, String? ga) {
  if (ga == null) return false;
  final v = busValues[ga];
  return v == true || v == 1;
}

bool _busLevelOn(Map<String, dynamic> busValues, String? ga) {
  if (ga == null) return false;
  final v = busValues[ga];
  if (v is num) return v > 0;
  return v == true || v == 1;
}

bool deviceLightIsOn(Device d, Map<String, dynamic> busValues) {
  switch (d.type) {
    case DeviceType.lightSwitch:
    case DeviceType.lightDimmer:
      final swGa = d.ga['switch_status'] ?? d.ga['switch'];
      if (swGa == null) return false;
      return _busBoolOn(busValues, swGa);
    case DeviceType.rgbwWw:
      // Optionele aan/uit-GA eerst.
      final onGa = d.ga['on_status'] ??
          d.ga['on'] ??
          d.ga['switch_status'] ??
          d.ga['switch'];
      if (onGa != null) return _busBoolOn(busValues, onGa);
      // Tunable white / CCT%: helderheid > 0.
      if (_busLevelOn(busValues, d.ga['bright_status']) ||
          _busLevelOn(busValues, d.ga['bright']) ||
          _busLevelOn(busValues, d.ga['dim_status']) ||
          _busLevelOn(busValues, d.ga['dim_value'])) {
        return true;
      }
      // Aparte WW/CW of RGB-kanalen.
      for (final k in const ['ww', 'cw', 'w', 'r', 'g', 'b', 'rgbw251']) {
        if (_busLevelOn(busValues, d.ga[k])) return true;
      }
      final rgbGa = d.ga['rgb232'];
      if (rgbGa != null) {
        final rgb = busValues[rgbGa];
        if (rgb is Map) {
          final r = (rgb['red'] as num?)?.toDouble() ?? 0;
          final g = (rgb['green'] as num?)?.toDouble() ?? 0;
          final b = (rgb['blue'] as num?)?.toDouble() ?? 0;
          if (r > 0 || g > 0 || b > 0) return true;
        } else if (_busLevelOn(busValues, rgbGa)) {
          return true;
        }
      }
      return false;
    default:
      return false;
  }
}

bool deviceIsHeater(Device d) {
  if (d.type != DeviceType.universal) return false;
  final cfg = d.raw['universal'];
  if (cfg is! Map) return false;
  return cfg['icon'] == 'heater';
}

List<Device> heaterDevicesOf(Iterable<Device> devices) => [
      for (final d in devices)
        if (deviceIsHeater(d)) d,
    ];

bool deviceHeaterIsActive(Device d, Map<String, dynamic> busValues) {
  if (!deviceIsHeater(d)) return false;
  final cfg = d.raw['universal'];
  if (cfg is! Map) return false;
  final buttons =
      (cfg['buttons'] as List?)?.cast<Map<String, dynamic>>() ?? [];
  for (final b in buttons) {
    final ga = b['statusGa'] as String?;
    if (ga == null) continue;
    final v = busValues[ga];
    if (v == true || v == 1) return true;
  }
  return false;
}

bool deviceFireplaceIsOn(
  Device d,
  Map<String, dynamic> busValues,
  Map<String, bool> fireplaceVirtual,
) {
  if (d.type != DeviceType.fireplace) return false;
  final cfg = d.raw['fireplace'] as Map<String, dynamic>?;
  if (cfg == null) return false;
  final workingOn = fireplaceWorkingOn(cfg, busValues);
  if (workingOn != null) return workingOn;
  final onOff = cfg['onOff'];
  if (onOff is! Map) return false;
  final ga = (onOff['statusGa'] ?? onOff['ga']) as String?;
  if (ga == null) return false;
  final busOn = busValues[ga] == true || busValues[ga] == 1;
  final discreteMode =
      cfg['controlMode'] == 'discrete' && cfg['discreteLevel'] != null;
  return FireplaceVirtualStore.resolveOn(
    discreteMode: discreteMode,
    virtual: fireplaceVirtual,
    deviceId: d.id,
    busOn: busOn,
  );
}

bool deviceAcIsOn(Device d, Map<String, dynamic> busValues) {
  if (d.type != DeviceType.ac) return false;
  final cfg = d.raw['ac'] as Map<String, dynamic>?;
  if (cfg == null) return false;
  final onOff = cfg['onOff'];
  if (onOff is! Map) return false;
  final ga = (onOff['statusGa'] ?? onOff['ga']) as String?;
  if (ga == null) return false;
  final v = busValues[ga];
  return v == true || v == 1;
}

bool deviceMediaIsPlaying(Device d, Map<String, MediaState> mediaStates) {
  if (!d.type.isMedia) return false;
  final ms = mediaStates[d.id];
  if (ms != null && ms.transport.isActive) return true;
  if (ms != null && ms.groupRole == MediaGroupRole.member) {
    final coordId = ms.groupCoordinatorId;
    if (coordId == null) return false;
    final coord = mediaStates[coordId];
    return coord != null && coord.transport.isActive;
  }
  return false;
}

/// Same "aan"-criteria as the dashboard header status icons, scoped to a
/// house system. Unknown slugs are treated as not-active so a query flag
/// cannot accidentally dump every device.
bool isHouseActivityDeviceOn({
  required String systemSlug,
  required Device device,
  required Map<String, dynamic> busValues,
  required Map<String, MediaState> mediaStates,
  required Map<String, bool> fireplaceVirtual,
}) {
  switch (systemSlug) {
    case 'verlichting':
      return deviceLightIsOn(device, busValues);
    case 'openhaard':
      return deviceFireplaceIsOn(device, busValues, fireplaceVirtual);
    case 'audio':
      return deviceMediaIsPlaying(device, mediaStates);
    case 'klimaat':
      return deviceAcIsOn(device, busValues);
    case kHeatersActivitySlug:
      return deviceHeaterIsActive(device, busValues);
    default:
      // Extra tegels: heater telt als aan (header-status).
      if (kHouseSystems.any((s) => s.slug == systemSlug)) return false;
      return deviceHeaterIsActive(device, busValues);
  }
}
