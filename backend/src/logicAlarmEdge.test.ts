import assert from "node:assert/strict";
import { test } from "node:test";
import {
  alarmEdge,
  type AlarmSnapshot
} from "./alarmLogicStatus";
import type { LogicAlarmState } from "./types";

function snap(
  parts: Array<[number, LogicAlarmState]>,
  knx: AlarmSnapshot["knxAlarm"] = "unknown"
): AlarmSnapshot {
  const satelPartitions = new Map(parts);
  return {
    state: "unknown",
    satelPartitions,
    satelArmModes: new Map(),
    knxAlarm: knx,
    knxMode: null
  };
}

test("alarmEdge: Satel uitloop and inloop are rising edges", () => {
  const disarmed = snap([[1, "disarmed"]]);
  const exit = snap([[1, "exit"]]);
  const armed = snap([[1, "armed"]]);
  const entry = snap([[1, "entry"]]);

  assert.equal(
    alarmEdge({ kind: "alarm", source: "satel", state: "exit" }, disarmed, exit, true),
    true
  );
  assert.equal(
    alarmEdge({ kind: "alarm", source: "satel", state: "armed" }, exit, armed, true),
    true
  );
  assert.equal(
    alarmEdge({ kind: "alarm", source: "satel", state: "entry" }, armed, entry, true),
    true
  );
  assert.equal(
    alarmEdge({ kind: "alarm", source: "any", state: "exit" }, disarmed, exit, true),
    true
  );
  // Arm/disarm still fire when the delay phase was skipped between polls.
  assert.equal(
    alarmEdge({ kind: "alarm", source: "satel", state: "armed" }, disarmed, armed, true),
    true
  );
  assert.equal(
    alarmEdge(
      { kind: "alarm", source: "satel", state: "disarmed" },
      armed,
      disarmed,
      true
    ),
    true
  );
  // Same state is not an edge.
  assert.equal(
    alarmEdge({ kind: "alarm", source: "satel", state: "exit" }, exit, exit, true),
    false
  );
  // Andere partitie nog in uitloop: nog niet "ingeschakeld".
  const oneArmedOneExit = snap([
    [1, "armed"],
    [2, "exit"]
  ]);
  const bothExit = snap([
    [1, "exit"],
    [2, "exit"]
  ]);
  assert.equal(
    alarmEdge(
      { kind: "alarm", source: "satel", state: "armed" },
      bothExit,
      oneArmedOneExit,
      true
    ),
    false
  );
  const bothArmed = snap([
    [1, "armed"],
    [2, "armed"]
  ]);
  assert.equal(
    alarmEdge(
      { kind: "alarm", source: "satel", state: "armed" },
      oneArmedOneExit,
      bothArmed,
      true
    ),
    true
  );
});
