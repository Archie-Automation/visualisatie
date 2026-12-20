import assert from "node:assert/strict";
import { test } from "node:test";
import { mapSatelState } from "./alarmLogicStatus";

test("mapSatelState: Disarmed is not Armed (substring trap)", () => {
  // Regression: "disarmed".includes("armed") === true broke alarm-uit logic.
  assert.equal(mapSatelState("Disarmed"), "disarmed");
  assert.equal(mapSatelState("disarmed"), "disarmed");
  assert.equal(mapSatelState("Armed"), "armed");
  assert.equal(mapSatelState("Exit_Delay"), "exit");
  assert.equal(mapSatelState("Entry_Delay"), "entry");
  assert.equal(mapSatelState("Alarm"), "alarm");
  assert.equal(mapSatelState("Fire_Alarm"), "alarm");
  assert.equal(mapSatelState("exit"), "exit");
});
