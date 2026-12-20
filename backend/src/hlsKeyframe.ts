/**
 * Safari start HLS pas als een segment SPS, PPS en een IDR bevat.
 * go2rtc zet de eerste segmenten soms midden in een GOP, zonder die NAL's.
 * ffmpeg wacht op het volgende keyframe; de iPhone-speler stopt.
 */

const STARTABLE_WAIT_MS = 4_000;
const STARTABLE_POLL_MS = 200;

/** Sessie-id's waarvan de eerste playlist al een startbaar segment had. */
const primed = new Map<string, number>();
const PRIMED_TTL_MS = 10 * 60_000;

export function mpegTsHasSpsAndIdr(buf: Buffer): boolean {
  const payload = tsPayload(buf);
  let sps = false;
  let idr = false;
  for (let i = 0; i + 4 < payload.length; i++) {
    const start3 = payload[i] === 0 && payload[i + 1] === 0 && payload[i + 2] === 1;
    const start4 =
      payload[i] === 0 &&
      payload[i + 1] === 0 &&
      payload[i + 2] === 0 &&
      payload[i + 3] === 1;
    if (!start3 && !start4) continue;
    const nalAt = i + (start4 ? 4 : 3);
    if (nalAt >= payload.length) break;
    const nal = payload[nalAt]! & 0x1f;
    if (nal === 7) sps = true;
    if (nal === 5) idr = true;
    if (sps && idr) return true;
    i = nalAt;
  }
  return false;
}

export function hlsSessionId(playlistUrl: string): string | null {
  try {
    return new URL(playlistUrl).searchParams.get("id");
  } catch {
    return null;
  }
}

export function playlistSegmentUrls(body: string, playlistUrl: string): string[] {
  const out: string[] = [];
  for (const line of body.split("\n")) {
    const t = line.trim();
    if (!t || t.startsWith("#")) continue;
    try {
      out.push(new URL(t, playlistUrl).toString());
    } catch {
      /* regel die geen URL is */
    }
  }
  return out;
}

export function isMediaPlaylist(body: string): boolean {
  return body.includes("#EXTINF") && !body.includes("#EXT-X-STREAM-INF");
}

/**
 * Eerste playlist van een sessie: wacht tot er een segment is waarmee Safari
 * kan beginnen. Latere playlist-verversingen niet ophouden.
 */
export async function primeHlsPlaylist(
  playlistUrl: string,
  body: string,
  fetchSegment: (url: string) => Promise<Buffer | null>
): Promise<string> {
  if (!isMediaPlaylist(body)) return body;
  const id = hlsSessionId(playlistUrl);
  const now = Date.now();
  if (id) {
    const seen = primed.get(id);
    if (seen && now - seen < PRIMED_TTL_MS) return body;
  }

  const deadline = now + STARTABLE_WAIT_MS;
  let current = body;
  let url = playlistUrl;
  while (Date.now() < deadline) {
    if (await playlistHasStart(current, url, fetchSegment)) {
      if (id) primed.set(id, Date.now());
      return current;
    }
    await new Promise((r) => setTimeout(r, STARTABLE_POLL_MS));
    try {
      const res = await fetch(url, { signal: AbortSignal.timeout(3_000) });
      if (!res.ok) break;
      current = await res.text();
    } catch {
      break;
    }
  }
  if (id) primed.set(id, Date.now());
  return current;
}

async function playlistHasStart(
  body: string,
  playlistUrl: string,
  fetchSegment: (url: string) => Promise<Buffer | null>
): Promise<boolean> {
  for (const seg of playlistSegmentUrls(body, playlistUrl)) {
    const buf = await fetchSegment(seg);
    if (buf && mpegTsHasSpsAndIdr(buf)) return true;
  }
  return false;
}

function tsPayload(buf: Buffer): Buffer {
  if (buf.length < 188 || buf[0] !== 0x47) return buf;
  const parts: Buffer[] = [];
  for (let off = 0; off + 188 <= buf.length; off += 188) {
    if (buf[off] !== 0x47) continue;
    const adaptation = (buf[off + 3]! >> 4) & 0x3;
    if (adaptation === 0 || adaptation === 2) continue;
    let i = off + 4;
    if (adaptation === 3) {
      const len = buf[off + 4] ?? 0;
      i = off + 5 + len;
    }
    if (i < off + 188) parts.push(buf.subarray(i, off + 188));
  }
  return parts.length ? Buffer.concat(parts) : buf;
}
