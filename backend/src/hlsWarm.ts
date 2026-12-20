/**
 * Houdt per stream één HLS-sessie open. Opnieuw openen, ook via remote,
 * krijgt dan meteen een playlist met segmenten in plaats van een nieuwe
 * sessie die weer op het eerste keyframe wacht.
 */

import { isMediaPlaylist, playlistSegmentUrls } from "./hlsKeyframe";

export type WarmHls = {
  url: string;
  body: string;
  mediaUrl: string | null;
};

type Entry = WarmHls & { at: number };

const warm = new Map<string, Entry>();
const FRESH_MS = 2_500;

export function mediaPlaylistUrl(masterBody: string, masterUrl: string): string | null {
  if (isMediaPlaylist(masterBody)) return masterUrl;
  const refs = playlistSegmentUrls(masterBody, masterUrl);
  return refs[0] ?? null;
}

export async function openWarmHls(mediaBase: string, src: string): Promise<WarmHls> {
  const hit = warm.get(src);
  if (hit && Date.now() - hit.at < FRESH_MS) {
    return { url: hit.url, body: hit.body, mediaUrl: hit.mediaUrl };
  }
  return refreshWarmHls(mediaBase, src);
}

export async function refreshWarmHls(mediaBase: string, src: string): Promise<WarmHls> {
  const base = mediaBase.replace(/\/+$/, "");
  const existing = warm.get(src);
  if (existing?.mediaUrl) {
    try {
      const res = await fetch(existing.mediaUrl, { signal: AbortSignal.timeout(4_000) });
      if (res.ok) {
        const media = await res.text();
        if (isMediaPlaylist(media)) {
          existing.at = Date.now();
          return { url: existing.url, body: existing.body, mediaUrl: existing.mediaUrl };
        }
      }
    } catch {
      /* sessie is weg; hieronder opnieuw openen */
    }
  }

  const masterUrl = `${base}/api/stream.m3u8?src=${encodeURIComponent(src)}`;
  const res = await fetch(masterUrl, { signal: AbortSignal.timeout(8_000) });
  if (!res.ok) throw new Error(`hls warm ${res.status}`);
  const body = await res.text();
  if (!body.includes("#EXTM3U")) throw new Error("hls warm empty");
  const entry: Entry = {
    url: masterUrl,
    body,
    mediaUrl: mediaPlaylistUrl(body, masterUrl),
    at: Date.now()
  };
  warm.set(src, entry);
  return { url: entry.url, body: entry.body, mediaUrl: entry.mediaUrl };
}

export function startHlsWarmKeeper(
  mediaBase: () => string,
  listSrc: () => string[]
): () => void {
  let stopped = false;
  let timer: ReturnType<typeof setTimeout> | null = null;

  const tick = async () => {
    if (stopped) return;
    const base = mediaBase();
    for (const src of listSrc()) {
      if (stopped) break;
      await refreshWarmHls(base, src).catch(() => undefined);
    }
    if (!stopped) timer = setTimeout(() => void tick(), 1_000);
  };

  timer = setTimeout(() => void tick(), 1_500);
  return () => {
    stopped = true;
    if (timer) clearTimeout(timer);
  };
}
