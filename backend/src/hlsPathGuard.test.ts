import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { hlsUpstreamPathAllowed } from "./hlsPathGuard";
import type { CameraDevice } from "./types";

const cam: CameraDevice = {
  id: "tuin-cam",
  name: "Tuin",
  type: "camera",
  camera: { rtsp: "rtsp://x" }
};

describe("hlsUpstreamPathAllowed", () => {
  it("allows hls segments for matching src", () => {
    assert.equal(
      hlsUpstreamPathAllowed("hls/tuin-cam/segment0.ts", "?src=tuin-cam", cam),
      true
    );
  });

  it("rejects path traversal", () => {
    assert.equal(hlsUpstreamPathAllowed("../etc/passwd", "", cam), false);
  });

  it("rejects wrong src", () => {
    assert.equal(
      hlsUpstreamPathAllowed("hls/other/seg.ts", "?src=other", cam),
      false
    );
  });

  it("rejects non-hls api paths", () => {
    assert.equal(hlsUpstreamPathAllowed("streams", "", cam), false);
    assert.equal(hlsUpstreamPathAllowed("config", "", cam), false);
  });

  it("allows go2rtc hls/playlist.m3u8 (stream zit in ?id=, niet in het pad)", () => {
    assert.equal(
      hlsUpstreamPathAllowed("hls/playlist.m3u8", "?id=4cr6nHHe", cam),
      true
    );
    assert.equal(
      hlsUpstreamPathAllowed("hls/segment.ts", "?id=4cr6nHHe&n=0", cam),
      true
    );
  });
});
