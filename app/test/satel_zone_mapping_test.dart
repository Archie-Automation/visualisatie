import 'package:flutter_test/flutter_test.dart';
import 'package:archie_os/src/satel_api.dart';

void main() {
  test('zone mapping keeps room, visibility and partition on panel re-read', () {
    const existing = [
      SatelZoneMapping(
        zoneNumber: 3,
        name: 'Oud',
        deviceType: 'pir_beweging',
        roomId: 'room-living',
        roomName: 'Woonkamer',
        partition: 1,
        visible: false,
      ),
    ];
    const discovered = [
      SatelZoneMapping(
        zoneNumber: 3,
        name: 'Beweging woonkamer',
        deviceType: 'pir_beweging',
        partition: 2,
      ),
    ];
    final merged = mergeImportedSatelZones(existing, discovered);
    expect(merged, hasLength(1));
    expect(merged.first.name, 'Beweging woonkamer');
    expect(merged.first.roomId, 'room-living');
    expect(merged.first.roomName, 'Woonkamer');
    expect(merged.first.visible, isFalse);
    expect(merged.first.partition, 2);
    expect(merged.first.toJson()['visible'], isFalse);
    expect(merged.first.toJson()['room_id'], 'room-living');
  });

  test('missing visible flag stays shown in the app', () {
    final z = SatelZone.fromJson({
      'zone_number': 1,
      'name': 'Voordeur',
      'room': 'Hal',
      'room_id': 'room-hall',
      'device_type': 'magneetcontact',
      'violated': false,
    });
    expect(z.visible, isTrue);
    final status = SatelStatus(
      connected: true,
      partitions: const [],
      rooms: const [],
      allZones: [
        z,
        const SatelZone(
          zoneNumber: 2,
          name: 'Kast',
          room: 'Hal',
          roomId: 'room-hall',
          deviceType: 'magneetcontact',
          violated: false,
          visible: false,
        ),
      ],
    );
    expect(status.zonesForRoomId('room-hall').map((e) => e.zoneNumber), [1]);
  });
}
