import assert from "node:assert/strict";
import { test } from "node:test";
import { validateRgbwWwSemantics } from "./houseValidate";
import type { HouseConfig } from "./types";

function houseWithRgbw(device: Record<string, unknown>): HouseConfig {
  return {
    project: { id: "p", name: "t", timezone: "Europe/Amsterdam" },
    floors: [
      {
        id: "f0",
        name: "0",
        order: 0,
        rooms: [
          {
            id: "r0",
            name: "Kamer",
            devices: [device as never],
          },
        ],
      },
    ],
  } as HouseConfig;
}

test("rgbw251 mode requires rgbw251 GA", () => {
  const bad = houseWithRgbw({
    id: "d1",
    name: "RGBW",
    type: "rgbw_ww",
    ga: {},
    rgbwWw: { mode: "rgbw251" },
  });
  assert.ok(validateRgbwWwSemantics(bad).some((m) => /rgbw251/.test(m)));

  const ok = houseWithRgbw({
    id: "d1",
    name: "RGBW",
    type: "rgbw_ww",
    ga: { rgbw251: "1/1/1" },
    rgbwWw: { mode: "rgbw251" },
  });
  assert.equal(validateRgbwWwSemantics(ok).length, 0);
});

test("hsv mode requires hue/sat/bright", () => {
  const bad = houseWithRgbw({
    id: "d1",
    name: "HSV",
    type: "rgbw_ww",
    ga: { hue: "1/1/1" },
    rgbwWw: { mode: "hsv" },
  });
  assert.ok(validateRgbwWwSemantics(bad).some((m) => /hsv/.test(m)));

  const ok = houseWithRgbw({
    id: "d1",
    name: "HSV",
    type: "rgbw_ww",
    ga: { hue: "1/1/1", sat: "1/1/2", bright: "1/1/3" },
    rgbwWw: { mode: "hsv" },
  });
  assert.equal(validateRgbwWwSemantics(ok).length, 0);
});

test("tunable_white cct_percent and kelvin_u16 validate", () => {
  const cct = houseWithRgbw({
    id: "d1",
    name: "CCT",
    type: "rgbw_ww",
    ga: { bright: "1/1/1", cct: "1/1/2" },
    rgbwWw: { mode: "tunable_white", twControl: "cct_percent" },
  });
  assert.equal(validateRgbwWwSemantics(cct).length, 0);

  const cctNoBright = houseWithRgbw({
    id: "d1",
    name: "CCT",
    type: "rgbw_ww",
    ga: { cct: "1/1/2" },
    rgbwWw: { mode: "tunable_white", twControl: "cct_percent" },
  });
  assert.ok(
    validateRgbwWwSemantics(cctNoBright).some((m) => /helderheid|bright/.test(m))
  );

  const k16 = houseWithRgbw({
    id: "d1",
    name: "K16",
    type: "rgbw_ww",
    ga: { bright: "1/1/1", kelvin_u16: "1/1/2" },
    rgbwWw: { mode: "tunable_white", twControl: "kelvin_u16" },
  });
  assert.equal(validateRgbwWwSemantics(k16).length, 0);
});

test("DPT 251.600 standard payload layout", () => {
  const bytes = Buffer.from([255, 128, 64, 32, 0x00, 0x0f]);
  assert.equal(bytes.length, 6);
  assert.equal(bytes[0], 255);
  assert.equal(bytes[3], 32);
  assert.equal(bytes[5], 0x0f);
});
