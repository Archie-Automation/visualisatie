/**
 * Safari start HLS pas als een segment SPS, PPS en een IDR bevat.
 * go2rtc zet de eerste segmenten soms midden in een GOP, zonder die NAL's.
 * ffmpeg wacht op het volgende keyframe; de iPhone-speler stopt.
 */

const STARTABLE_WAIT_MS = 8_000;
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
 * Laat segmenten voor `dropCount` weg en schuift de mediasequentie mee.
 * Safari begint bij het eerste segment; dat moet het segment met het keyframe zijn.
 */
export function trimPlaylistFromSegment(body: string, dropCount: number): string {
  if (dropCount <= 0) return body;
  const lines = body.split("\n");
  const out: string[] = [];
  let dropped = 0;
  let pendingExtinf: string | null = null;
  for (const line of lines) {
    const t = line.trim();
    if (t.startsWith("#EXT-X-MEDIA-SEQUENCE:")) {
      const n = Number(t.slice("#EXT-X-MEDIA-SEQUENCE:".length));
      out.push(Number.isFinite(n) ? `#EXT-X-MEDIA-SEQUENCE:${n + dropCount}` : line);
      continue;
    }
    if (t.startsWith("#EXTINF")) {
      pendingExtinf = line;
      continue;
    }
    if (t && !t.startsWith("#")) {
      if (dropped < dropCount) {
        dropped++;
        pendingExtinf = null;
        continue;
      }
      if (pendingExtinf) out.push(pendingExtinf);
      pendingExtinf = null;
      out.push(line);
      continue;
    }
    if (pendingExtinf) {
      out.push(pendingExtinf);
      pendingExtinf = null;
    }
    out.push(line);
  }
  return out.join("\n");
}

/**
 * Eerste playlist van een sessie: wacht tot het eerste segment waarmee
 * Safari begint een keyframe heeft. Latere playlist-verversingen niet ophouden.
 * Zonder keyframe blijft de sessie ongeprimed, zodat de volgende verversing opnieuw wacht.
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
  const url = playlistUrl;
  while (Date.now() < deadline) {
    const startAt = await firstStartableIndex(current, url, fetchSegment, deadline);
    if (startAt >= 0) {
      if (id) primed.set(id, Date.now());
      return trimPlaylistFromSegment(current, startAt);
    }
    const left = deadline - Date.now();
    if (left <= 0) break;
    await new Promise((r) => setTimeout(r, Math.min(STARTABLE_POLL_MS, left)));
    if (Date.now() >= deadline) break;
    try {
      const res = await fetch(url, {
        signal: AbortSignal.timeout(Math.min(3_000, Math.max(250, deadline - Date.now())))
      });
      if (!res.ok) break;
      current = await res.text();
      if (!isMediaPlaylist(current)) break;
    } catch {
      break;
    }
  }
  return current;
}

async function firstStartableIndex(
  body: string,
  playlistUrl: string,
  fetchSegment: (url: string) => Promise<Buffer | null>,
  deadline: number
): Promise<number> {
  const segs = playlistSegmentUrls(body, playlistUrl);
  for (let i = 0; i < segs.length; i++) {
    if (Date.now() >= deadline) return -1;
    const buf = await fetchSegment(segs[i]!);
    if (buf && mpegTsHasSpsAndIdr(buf)) return i;
  }
  return -1;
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
