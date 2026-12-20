import { test } from "node:test";
import assert from "node:assert/strict";
import {
  sceneActionsForBus,
  sceneFeedbackGa,
  sceneFeedbackMatches
} from "./scenes";
import type { HouseConfig, SceneAction } from "./types";

const cfg = {
  floors: [
    {
      id: "f",
      name: "BG",
      rooms: [
        {
          id: "r",
          name: "Kantoor",
          devices: [
            {
              id: "dim1",
              name: "Spot",
              type: "light_dimmer",
              ga: {
                switch: "1/1/1",
                dim_value: "1/1/2",
                switch_status: "1/1/3",
                dim_status: "1/1/4"
              }
            }
          ]
        }
      ]
    }
  ]
} as unknown as HouseConfig;

test("oude dimmerscene slaat het schakelbit over als de dimwaarde erbij zit", () => {
  const actions: SceneAction[] = [
    { ga: "1/1/1", role: "switch", value: true },
    { ga: "1/1/2", role: "dim_value", value: 40 }
  ];
  const out = sceneActionsForBus(actions, cfg);
  assert.deepEqual(out, [{ ga: "1/1/2", role: "dim_value", value: 40 }]);
});

test("dimmer zonder dimactie houdt het schakelbit", () => {
  const actions: SceneAction[] = [{ ga: "1/1/1", role: "switch", value: false }];
  const out = sceneActionsForBus(actions, cfg);
  assert.equal(out.length, 1);
  assert.equal(out[0]?.ga, "1/1/1");
});

test("scene kijkt naar de status-GA van dimmer en schakelaar", () => {
  assert.equal(sceneFeedbackGa(cfg, "1/1/2"), "1/1/4");
  assert.equal(sceneFeedbackGa(cfg, "1/1/1"), "1/1/3");
  assert.equal(sceneFeedbackGa(cfg, "9/9/9"), undefined);
});

test("scene-terugmelding accepteert 1% afronding en geen gemist niveau", () => {
  assert.equal(sceneFeedbackMatches(10, 11), true);
  assert.equal(sceneFeedbackMatches(38, 0), false);
  assert.equal(sceneFeedbackMatches(true, false), false);
  assert.equal(sceneFeedbackMatches(false, 0), true);
});
