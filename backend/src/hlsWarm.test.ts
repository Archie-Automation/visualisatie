import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { mediaPlaylistUrl } from "./hlsWarm";

describe("mediaPlaylistUrl", () => {
  it("volgt de master naar de media-playlist", () => {
    const body = [
      "#EXTM3U",
      '#EXT-X-STREAM-INF:BANDWIDTH=192000,CODECS="avc1.640029"',
      "hls/playlist.m3u8?id=abc"
    ].join("\n");
    assert.equal(
      mediaPlaylistUrl(body, "http://127.0.0.1:1984/api/stream.m3u8?src=cam"),
      "http://127.0.0.1:1984/api/hls/playlist.m3u8?id=abc"
    );
  });

  it("houdt een media-playlist op dezelfde url", () => {
    const url = "http://127.0.0.1:1984/api/hls/playlist.m3u8?id=abc";
    assert.equal(mediaPlaylistUrl("#EXTM3U\n#EXTINF:0.5,\nseg.ts\n", url), url);
  });
});
