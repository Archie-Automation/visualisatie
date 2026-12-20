import assert from "node:assert/strict";
import { test } from "node:test";
import {
  alarmEdge,
  alarmStartupChange,
  type AlarmSnapshot
} from "./alarmLogicStatus";
import { logicRunsOnRestart } from "./logicRuntime";
import type { LogicAlarmState } from "./types";

function snap(
  parts: Array<[number, LogicAlarmState]>,
  knx: AlarmSnapshot["knxAlarm"] = "unknown"
): AlarmSnapshot {
  return {
    state: "unknown",
    satelPartitions: new Map(parts),
    satelArmModes: new Map(),
    knxAlarm: knx,
    knxMode: null
  };
}

test("logicRunsOnRestart: missing flag keeps the start fire", () => {
  assert.equal(logicRunsOnRestart({}), true);
  assert.equal(logicRunsOnRestart({ runOnRestart: true }), true);
  assert.equal(logicRunsOnRestart({ runOnRestart: false }), false);
});

test("alarmStartupChange: first Satel poll looks like an armed edge", () => {
  const empty = snap([]);
  const armed = snap([[1, "armed"]], "disarmed");
  assert.equal(
    alarmEdge({ kind: "alarm", source: "satel", state: "armed" }, empty, armed, true),
    true
  );
  assert.equal(
    alarmStartupChange(empty, armed, { satel: false, knx: false }),
    true
  );
  assert.equal(
    alarmStartupChange(armed, snap([[1, "disarmed"]], "disarmed"), {
      satel: true,
      knx: true
    }),
    false
  );
});

test("alarmStartupChange: KNX alarm leaving unknown is a start observation", () => {
  const unknown = snap([], "unknown");
  const armed = snap([], "armed");
  assert.equal(
    alarmStartupChange(unknown, armed, { satel: false, knx: false }),
    true
  );
  assert.equal(
    alarmStartupChange(unknown, armed, { satel: false, knx: true }),
    false
  );
});
