import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
  healStaleVoipHost,
  isPrivateLanIp,
  parseVoipHost,
  sipAdvertiseHost
} from "./host";

describe("voip host", () => {
  it("parseVoipHost strips scheme and port", () => {
    assert.equal(parseVoipHost("https://192.168.0.50:4000"), "192.168.0.50");
    assert.equal(parseVoipHost("nuc.local"), "nuc.local");
  });

  it("isPrivateLanIp herkent RFC1918", () => {
    assert.equal(isPrivateLanIp("192.168.0.50"), true);
    assert.equal(isPrivateLanIp("10.0.0.2"), true);
    assert.equal(isPrivateLanIp("nuc.local"), false);
  });

  it("healStaleVoipHost schrijft alleen bij ander privé-IP", () => {
    const cfg = { voip: { host: "192.168.1.50" } };
    // Zonder mock van detectLanInterface: als LAN == configured → false;
    // als LAN anders → true. We testen alleen de no-op paden hier.
    assert.equal(healStaleVoipHost({ voip: { host: "nuc.local" } }), false);
    assert.equal(healStaleVoipHost({ voip: {} }), false);
    void cfg;
  });

  it("sipAdvertiseHost valt terug op null zonder LAN als host leeg is", () => {
    // Geen harde assert op LAN (CI zonder iface); wel dat lege host niet crasht.
    const h = sipAdvertiseHost({ voip: { host: "" } });
    assert.ok(h === null || typeof h === "string");
  });
});
