import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { encodeDpt10, encodeDpt11 } from "./knxClock";

describe("knxClock DPT encode", () => {
  it("encodes DPT10.001 Monday 14:05:09", () => {
    const buf = encodeDpt10({
      year: 2026,
      month: 3,
      day: 16,
      hour: 14,
      minute: 5,
      second: 9,
      dow: 1
    });
    assert.equal(buf.length, 3);
    assert.equal(buf[0], (1 << 5) | 14);
    assert.equal(buf[1], 5);
    assert.equal(buf[2], 9);
  });

  it("encodes DPT11.001 2026-12-13", () => {
    const buf = encodeDpt11({
      year: 2026,
      month: 12,
      day: 13,
      hour: 0,
      minute: 0,
      second: 0,
      dow: 7
    });
    assert.deepEqual([...buf], [13, 12, 26]);
  });
});
