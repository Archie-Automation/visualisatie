import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { buildGo2rtcYaml } from "./cameras";
import type { CameraDevice } from "./types";

function cam(id: string, rtsp: string): CameraDevice {
  return {
    id,
    name: id,
    type: "camera",
    camera: { rtsp, go2rtcVideoOnly: true }
  };
}

describe("go2rtc yaml", () => {
  it("houdt elke stream open via preload", () => {
    const yaml = buildGo2rtcYaml(
      [cam("tuin", "rtsp://user:pw@192.168.1.40:554/stream1")],
      [],
      null
    );
    assert.match(yaml, /^ {2}tuin: /m);
    assert.match(yaml, /^preload:\n {2}tuin: ""$/m);
  });

  it("zet directe camera's native met TCP + timeout (geen ffmpeg:)", () => {
    const yaml = buildGo2rtcYaml(
      [cam("voor", "rtsp://user:pw@192.168.0.40:554/stream1")],
      [],
      "C:\\\\tools\\\\ffmpeg.exe"
    );
    assert.match(
      yaml,
      /voor: "rtsp:\/\/user:pw@192\.168\.0\.40:554\/stream1#media=video#timeout=30#rtsp=tcp"/
    );
    assert.doesNotMatch(yaml, /ffmpeg:rtsp:\/\/user:pw@192\.168\.0\.40/);
  });

  it("negeert go2rtcFfmpeg op directe camera's (native blijft)", () => {
    const yaml = buildGo2rtcYaml(
      [
        {
          id: "cam1",
          name: "cam1",
          type: "camera",
          camera: {
            rtsp: "rtsp://u:p@10.0.0.5/live",
            go2rtcFfmpeg: true,
            go2rtcVideoOnly: true
          }
        }
      ],
      [],
      "ffmpeg"
    );
    assert.match(yaml, /#media=video#timeout=30#rtsp=tcp/);
    assert.doesNotMatch(yaml, /ffmpeg:rtsp:\/\/u:p@10\.0\.0\.5\/live/);
  });
});
