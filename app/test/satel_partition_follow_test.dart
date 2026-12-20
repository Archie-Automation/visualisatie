import 'package:archie_os/src/satel_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const woning = SatelPartitionConfig(number: 1, name: 'Woning');
  const garage = SatelPartitionConfig(
    number: 2,
    name: 'Garage',
    visible: false,
    followPartition: 1,
  );

  test('hidden partition json keeps follow link', () {
    final json = garage.toJson();
    expect(json['visible'], isFalse);
    expect(json['follow_partition'], 1);
    final back = SatelPartitionConfig.fromJson({
      'number': 2,
      'name': 'Garage',
      ...json,
    });
    expect(back.visible, isFalse);
    expect(back.followPartition, 1);
    expect(woning.toJson().containsKey('visible'), isFalse);
  });

  test('hidden partition without a visible main stays controllable', () {
    final loose = garage.copyWith(followPartition: 9);
    expect(
      satelPartitionFollows(loose, {1: woning, 2: loose}),
      isNull,
    );
    expect(
      satelHiddenPartitionError([woning, loose]),
      isNotNull,
    );
    expect(satelHiddenPartitionError([woning, garage]), isNull);
  });

  test('main partition shows the worst linked status', () {
    const status = SatelStatus(
      connected: true,
      partitions: [
        SatelPartitionInfo(
          number: 1,
          name: 'Woning',
          state: SatelPartitionState.armed,
          armedMode: 0,
        ),
        SatelPartitionInfo(
          number: 2,
          name: 'Garage',
          state: SatelPartitionState.alarm,
        ),
      ],
      rooms: [],
      allZones: [],
    );
    final shown = satelDisplayPartitions(status, [woning, garage]);
    expect(shown, hasLength(1));
    expect(shown.single.number, 1);
    expect(shown.single.name, 'Woning');
    expect(shown.single.state, SatelPartitionState.alarm);
    expect(satelControlGroup([woning, garage], 1), [1, 2]);
  });

  test('hidden zones stay off the dock until alarm or a blocked arm', () {
    const hidden = SatelZone(
      zoneNumber: 8,
      name: 'Poort',
      room: '',
      roomId: null,
      deviceType: 'magneetcontact',
      violated: true,
      visible: false,
      partition: 2,
    );
    expect(
      satelZoneShownOnAlarmDock(
        hidden,
        alarmActive: false,
        revealOpenHidden: false,
      ),
      isFalse,
    );
    expect(
      satelZoneShownOnAlarmDock(
        hidden,
        alarmActive: true,
        revealOpenHidden: false,
      ),
      isTrue,
    );
    expect(
      satelZoneShownOnAlarmDock(
        hidden,
        alarmActive: false,
        revealOpenHidden: true,
      ),
      isTrue,
    );
  });
}
