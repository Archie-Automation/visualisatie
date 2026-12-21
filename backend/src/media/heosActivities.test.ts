import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { parseDenonAvrBuffer } from "./denonAvr";
import {
  heosActiveActivityIds,
  newlyActiveActivities
} from "./heosActivities";

describe("parseDenonAvrBuffer", () => {
  it("reads Quick Select and input", () => {
    const parsed = parseDenonAvrBuffer("MSQUICK2\rSITV\r");
    assert.equal(parsed.quick, 2);
    assert.equal(parsed.input, "TV");
  });

  it("treats MSQUICK0 as no Quick Select", () => {
    const parsed = parseDenonAvrBuffer("MSQUICK0\r");
    assert.equal(parsed.quick, null);
  });
});

describe("heos activity edge", () => {
  it("seeds the first sample and fires only the rising activity", () => {
    const first = heosActiveActivityIds({
      quick: 1,
      currentUri: "inputs/tvaudio"
    });
    assert.deepEqual(first, ["quick:1", "input:inputs/tvaudio"]);
    assert.deepEqual(newlyActiveActivities(undefined, first), []);

    const prev = new Set(first);
    const same = heosActiveActivityIds({
      quick: 1,
      currentUri: "inputs/tvaudio"
    });
    assert.deepEqual(newlyActiveActivities(prev, same), []);

    const film = heosActiveActivityIds({
      quick: 2,
      currentUri: "inputs/bluray"
    });
    assert.deepEqual(newlyActiveActivities(prev, film), [
      "quick:2",
      "input:inputs/bluray"
    ]);
  });
});
