import 'package:flutter_test/flutter_test.dart';

import 'package:archie_os/src/server_update.dart';

ServerUpdateStatus _s(String state, {String message = ''}) => ServerUpdateStatus(
      state: state,
      message: message,
      agentReady: true,
    );

void main() {
  test('idle after running is success, not a 25-minute wait', () {
    expect(
      decideServerUpdateWait(
        status: _s('idle', message: 'Wacht op update-opdracht.'),
        sawBusy: true,
        sawOutage: false,
      ),
      ServerUpdateWaitDecision.success,
    );
  });

  test('idle after API outage is success', () {
    expect(
      decideServerUpdateWait(
        status: _s('idle', message: 'Wacht op update-opdracht.'),
        sawBusy: false,
        sawOutage: true,
      ),
      ServerUpdateWaitDecision.success,
    );
  });

  test('queued and running keep waiting', () {
    expect(
      decideServerUpdateWait(
        status: _s('running', message: 'Software bouwen.'),
        sawBusy: true,
        sawOutage: false,
      ),
      ServerUpdateWaitDecision.wait,
    );
  });

  test('error is error', () {
    expect(
      decideServerUpdateWait(
        status: _s('error', message: 'mislukt'),
        sawBusy: true,
        sawOutage: false,
      ),
      ServerUpdateWaitDecision.error,
    );
  });

  test('leftover success from the previous run keeps waiting', () {
    expect(
      decideServerUpdateWait(
        status: const ServerUpdateStatus(
          state: 'success',
          message: 'Server wordt bijgewerkt.',
          agentReady: true,
          finishedAt: '2026-12-23T21:46:44Z',
        ),
        sawBusy: false,
        sawOutage: false,
        previousFinishedAt: '2026-12-23T21:46:44Z',
      ),
      ServerUpdateWaitDecision.wait,
    );
  });

  test('success with a newer finishedAt is this update', () {
    expect(
      decideServerUpdateWait(
        status: const ServerUpdateStatus(
          state: 'success',
          message: 'Server wordt bijgewerkt.',
          agentReady: true,
          finishedAt: '2026-12-23T22:10:01Z',
        ),
        sawBusy: false,
        sawOutage: false,
        previousFinishedAt: '2026-12-23T21:46:44Z',
      ),
      ServerUpdateWaitDecision.success,
    );
  });

  test('idle without a running update is not success', () {
    expect(
      decideServerUpdateWait(
        status: _s('idle', message: 'Wacht op update-opdracht.'),
        sawBusy: false,
        sawOutage: false,
      ),
      ServerUpdateWaitDecision.wait,
    );
  });

  test('progress hides the idle wait-for-command text', () {
    expect(
      serverUpdateProgressMessage(
        _s('idle', message: 'Wacht op update-opdracht.'),
      ),
      'Server wordt bijgewerkt.',
    );
  });
}
