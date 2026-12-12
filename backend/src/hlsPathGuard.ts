import { cameraPath } from "./cameras";
import type { CameraDevice, IntercomDevice } from "./types";

/**
 * HLS-segmentpaden naar go2rtc: alleen hls/… of stream-segmenten,
 * en `src` (query of pad) moet bij deze camera/intercom horen.
 */
export function hlsUpstreamPathAllowed(
  restPath: string,
  query: string,
  device: CameraDevice | IntercomDevice
): boolean {
  const rest = restPath.replace(/^\/+/, "");
  if (!rest || rest.includes("..") || rest.includes("\\")) return false;

  // go2rtc HLS: hls/<name>/… of stream.m3u8 / segment URLs under api/
  const okPrefix =
    rest.startsWith("hls/") ||
    rest.startsWith("stream.m3u8") ||
    rest.startsWith("frame.jpeg") ||
    /^[A-Za-z0-9._-]+\.(m4s|ts|mp4|m3u8)$/.test(rest) ||
    /^hls\/[A-Za-z0-9._-]+\//.test(rest);
  if (!okPrefix) return false;

  const expected = cameraPath(device);
  if (!expected) return false;

  // src= in query must match stream name when present
  if (query.startsWith("?")) {
    try {
      const params = new URLSearchParams(query.slice(1));
      const src = params.get("src");
      if (src != null && src !== expected) return false;
    } catch {
      return false;
    }
  }

  // Path embeds stream name: hls/<src>/…
  if (rest.startsWith("hls/")) {
    const name = rest.slice(4).split("/")[0] ?? "";
    if (name && name !== expected) return false;
  }

  return true;
}
