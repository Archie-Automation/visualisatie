import { test } from "node:test";
import assert from "node:assert/strict";
import { sceneActionsForBus } from "./scenes";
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
              ga: { switch: "1/1/1", dim_value: "1/1/2" }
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
