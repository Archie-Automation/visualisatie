import assert from "node:assert/strict";
import { test } from "node:test";
import { describeLogic } from "./logicDescribe";
import type { HouseConfig, LogicRule } from "./types";

const cfg = {
  project: { id: "p", name: "P" },
  floors: [
    {
      id: "f",
      name: "F",
      order: 0,
      rooms: [
        {
          id: "r",
          name: "R",
          devices: [
            {
              id: "lamp",
              name: "Hanglamp",
              type: "light_dimmer",
              ga: { dim_value: "1/1/1" }
            }
          ]
        }
      ]
    }
  ]
} as unknown as HouseConfig;

test("describeLogic names a device step with its dim level", () => {
  const rule: LogicRule = {
    id: "logic-1",
    enabled: true,
    description: "",
    trigger: { kind: "alarm", source: "any", state: "armed" },
    steps: [
      {
        kind: "device",
        deviceId: "lamp",
        actions: [{ ga: "1/1/1", role: "dim_value", value: 40 }]
      }
    ]
  };
  assert.equal(
    describeLogic(rule, cfg),
    "Als het alarm aan gaat, zet Hanglamp op 40%"
  );
});
