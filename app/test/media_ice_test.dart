import 'package:archie_os/src/media_ice.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hasTurnRelay herkent turn-url als string of lijst', () {
    expect(hasTurnRelay([
      {'urls': 'stun:stun.cloudflare.com:3478'},
    ]), isFalse);
    expect(hasTurnRelay([
      {'urls': 'stun:stun.cloudflare.com:3478'},
      {
        'urls': ['turn:turn.example.nl:3478?transport=udp'],
        'username': 'u',
        'credential': 'c',
      },
    ]), isTrue);
    expect(hasTurnRelay([
      {'urls': 'turns:turn.example.nl:5349'},
    ]), isTrue);
  });
}
