/**
 * go2rtc-HLS heeft per sessie één buffer: elk segment-verzoek leegt hem,
 * ongeacht `n`. Een sessie mag dus maar één lezer hebben. Hij blijft ook
 * alleen leven zolang er segmenten worden opgehaald (keepalive 5 s); alleen
 * de playlist verversen houdt hem niet open.
 *
 * Daarom houdt een keeper per stream een eigen sessie open door segmenten te
 * legen. Zo blijft go2rtc met de camera verbonden en start een kijker zonder
 * RTSP-opbouw. Elke kijker krijgt een eigen, nieuwe sessie.
 */

import { isMediaPlaylist, playlistSegmentUrls } from "./hlsKeyframe";

export type WarmHls = {
  url: string;
  body: string;
  mediaUrl: string | null;
};

export function mediaPlaylistUrl(masterBody: string, masterUrl: string): string | null {
  if (isMediaPlaylist(masterBody)) return masterUrl;
  const refs = playlistSegmentUrls(masterBody, masterUrl);
  return refs[0] ?? null;
}

/** Nieuwe go2rtc-sessie voor precies één lezer. */
export async function openHlsSession(mediaBase: string, src: string): Promise<WarmHls> {
  const base = mediaBase.replace(/\/+$/, "");
  const masterUrl = `${base}/api/stream.m3u8?src=${encodeURIComponent(src)}`;
  const res = await fetch(masterUrl, { signal: AbortSignal.timeout(8_000) });
  if (!res.ok) throw new Error(`hls open ${res.status}`);
  const body = await res.text();
  if (!body.includes("#EXTM3U")) throw new Error("hls open empty");
  return { url: masterUrl, body, mediaUrl: mediaPlaylistUrl(body, masterUrl) };
}

/** Bron -> segment-url van de keeper-sessie. */
const keepers = new Map<string, string>();
const opening = new Set<string>();

async function openKeeper(base: string, src: string): Promise<void> {
  if (opening.has(src)) return;
  opening.add(src);
  try {
    const s = await openHlsSession(base, src);
    if (!s.mediaUrl) return;
    const res = await fetch(s.mediaUrl, { signal: AbortSignal.timeout(4_000) });
    if (!res.ok) return;
    const seg = playlistSegmentUrls(await res.text(), s.mediaUrl)[0];
    if (seg) keepers.set(src, seg);
  } finally {
    opening.delete(src);
  }
}

async function keepAlive(base: string, src: string): Promise<void> {
  const seg = keepers.get(src);
  if (seg) {
    try {
      const res = await fetch(seg, { signal: AbortSignal.timeout(4_000) });
      if (res.ok) {
        await res.arrayBuffer();
        return;
      }
    } catch {
      /* sessie is weg; hieronder opnieuw openen */
    }
    keepers.delete(src);
  }
  await openKeeper(base, src);
}

/** Kijker opent een stream: start de keeper meteen als die er nog niet is. */
export function ensureHlsKeeper(mediaBase: string, src: string): void {
  if (keepers.has(src)) return;
  void openKeeper(mediaBase.replace(/\/+$/, ""), src).catch(() => undefined);
}

export function startHlsWarmKeeper(
  mediaBase: () => string,
  listSrc: () => string[]
): () => void {
  let stopped = false;
  let timer: ReturnType<typeof setTimeout> | null = null;

  const tick = async () => {
    if (stopped) return;
    const base = mediaBase().replace(/\/+$/, "");
    const wanted = new Set(listSrc());
    for (const src of keepers.keys()) {
      if (!wanted.has(src)) keepers.delete(src);
    }
    // Parallel: een offline camera blokkeert een segment-verzoek tot 3 s en
    // mag de keepalive van de andere niet laten verlopen.
    await Promise.all(
      [...wanted].map((src) => keepAlive(base, src).catch(() => undefined))
    );
    if (!stopped) timer = setTimeout(() => void tick(), 1_000);
  };

  timer = setTimeout(() => void tick(), 1_500);
  return () => {
    stopped = true;
    if (timer) clearTimeout(timer);
  };
}

/**
 * Segment dat bij het primen al uit de go2rtc-buffer is gehaald. De speler
 * krijgt het als eerste, anders mist hij het keyframe en wacht een hele GOP.
 */
const stash = new Map<string, { buf: Buffer; at: number }>();
const STASH_MS = 15_000;

/** Alleen MPEG-TS-segmenten; de playlist draagt hetzelfde sessie-id. */
function segmentSessionId(url: string): string | null {
  try {
    const u = new URL(url);
    if (!u.pathname.endsWith("/segment.ts")) return null;
    return u.searchParams.get("id");
  } catch {
    return null;
  }
}

export function stashHlsSegment(segmentUrl: string, buf: Buffer): void {
  const id = segmentSessionId(segmentUrl);
  if (!id) return;
  const now = Date.now();
  for (const [k, v] of stash) {
    if (now - v.at > STASH_MS) stash.delete(k);
  }
  stash.set(id, { buf, at: now });
}

export function takeHlsSegment(segmentUrl: string): Buffer | null {
  const id = segmentSessionId(segmentUrl);
  if (!id) return null;
  const hit = stash.get(id);
  if (!hit) return null;
  stash.delete(id);
  return Date.now() - hit.at > STASH_MS ? null : hit.buf;
}
