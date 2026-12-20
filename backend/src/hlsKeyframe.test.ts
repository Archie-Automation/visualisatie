import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
  isMediaPlaylist,
  mpegTsHasSpsAndIdr,
  playlistSegmentUrls,
  trimPlaylistFromSegment
} from "./hlsKeyframe";

function tsWithNals(nals: number[]): Buffer {
  const payload = Buffer.concat(
    nals.map((n) => Buffer.from([0, 0, 0, 1, n & 0x1f, 0x00]))
  );
  const pkt = Buffer.alloc(188, 0xff);
  pkt[0] = 0x47;
  pkt[1] = 0x40;
  pkt[2] = 0x00;
  pkt[3] = 0x10;
  payload.copy(pkt, 4);
  return pkt;
}

describe("mpegTsHasSpsAndIdr", () => {
  it("herkent SPS en IDR in een TS-pakket", () => {
    assert.equal(mpegTsHasSpsAndIdr(tsWithNals([9, 7, 8, 5])), true);
  });

  it("wijst een segment zonder keyframe af", () => {
    assert.equal(mpegTsHasSpsAndIdr(tsWithNals([9, 1])), false);
    assert.equal(mpegTsHasSpsAndIdr(tsWithNals([])), false);
  });
});

describe("playlistSegmentUrls", () => {
  it("maakt segmentregels absoluut", () => {
    const body = "#EXTM3U\n#EXTINF:0.5,\nsegment.ts?id=abc&n=0\n";
    assert.deepEqual(
      playlistSegmentUrls(body, "http://127.0.0.1:1984/api/hls/playlist.m3u8?id=abc"),
      ["http://127.0.0.1:1984/api/hls/segment.ts?id=abc&n=0"]
    );
  });

  it("onderscheidt media en master", () => {
    assert.equal(isMediaPlaylist("#EXTM3U\n#EXTINF:0.5,\nseg.ts\n"), true);
    assert.equal(
      isMediaPlaylist('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nplaylist.m3u8\n'),
      false
    );
  });

  it("laat segmenten voor het keyframe weg en schuift de sequentie", () => {
    const body = [
      "#EXTM3U",
      "#EXT-X-MEDIA-SEQUENCE:10",
      "#EXTINF:0.5,",
      "seg0.ts",
      "#EXTINF:0.5,",
      "seg1.ts",
      ""
    ].join("\n");
    assert.equal(
      trimPlaylistFromSegment(body, 1),
      ["#EXTM3U", "#EXT-X-MEDIA-SEQUENCE:11", "#EXTINF:0.5,", "seg1.ts", ""].join("\n")
    );
  });
});
