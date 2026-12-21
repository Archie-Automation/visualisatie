/**
 * Denon/Marantz AVR control protocol (telnet, TCP 23).
 * HEOS CLI reports play state and the current input id, not which
 * Quick Select is active. MSQUICK? and SI? fill that gap.
 *
 * Short connect / query / close: some receivers accept only one
 * telnet client, and Network Control must be on.
 */
import net from "node:net";
import { logger } from "../logger";

const AVR_PORT = 23;
const QUERY_TIMEOUT_MS = 1500;
const CACHE_MS = 2000;
const STALE_MS = 10_000;

export type DenonAvrStatus = {
  /** 1–6 when a Quick Select is active. null = MSQUICK0. undefined = unknown. */
  quick?: number | null;
  /** Raw SI token, e.g. "TV" or "BD". */
  input?: string;
};

type CacheEntry = { at: number; status: DenonAvrStatus };

const cache = new Map<string, CacheEntry>();
const inflight = new Map<string, Promise<DenonAvrStatus>>();

/** Parse one or more CR-separated AVR responses. */
export function parseDenonAvrBuffer(buf: string): DenonAvrStatus {
  const out: DenonAvrStatus = {};
  for (const raw of buf.split(/[\r\n]+/)) {
    const line = raw.trim().toUpperCase();
    if (!line) continue;
    const quick = /^MSQUICK([0-6])$/.exec(line);
    if (quick) {
      const n = Number(quick[1]);
      out.quick = n === 0 ? null : n;
      continue;
    }
    const input = /^SI([A-Z0-9/+\-]+)$/.exec(line);
    if (input && input[1] !== "?") out.input = input[1];
  }
  return out;
}

function cacheKey(host: string): string {
  return host.trim().toLowerCase();
}

/**
 * Query Quick Select and input. Returns the last good answer for a few
 * seconds when the socket fails, so a missed poll does not clear the activity.
 */
export async function queryDenonAvrCached(host: string): Promise<DenonAvrStatus> {
  const key = cacheKey(host);
  if (!key) return {};
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < CACHE_MS) return hit.status;

  const pending = inflight.get(key);
  if (pending) return pending;

  const job = queryDenonAvr(host)
    .then((status) => {
      if (status.quick !== undefined || status.input) {
        cache.set(key, { at: Date.now(), status });
        return status;
      }
      const prev = cache.get(key);
      if (prev && Date.now() - prev.at < STALE_MS) return prev.status;
      return status;
    })
    .catch((err: unknown) => {
      logger.debug({ err, host }, "denon avr query failed");
      const prev = cache.get(key);
      if (prev && Date.now() - prev.at < STALE_MS) return prev.status;
      return {};
    })
    .finally(() => {
      inflight.delete(key);
    });
  inflight.set(key, job);
  return job;
}

function queryDenonAvr(host: string): Promise<DenonAvrStatus> {
  return new Promise((resolve, reject) => {
    const socket = net.connect({ host: host.trim(), port: AVR_PORT });
    let buf = "";
    let settled = false;

    const finish = (err?: Error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      socket.removeAllListeners();
      socket.destroy();
      if (err) reject(err);
      else resolve(parseDenonAvrBuffer(buf));
    };

    const timer = setTimeout(() => {
      const parsed = parseDenonAvrBuffer(buf);
      if (parsed.quick !== undefined || parsed.input) finish();
      else finish(new Error("denon avr timeout"));
    }, QUERY_TIMEOUT_MS);

    socket.setTimeout(QUERY_TIMEOUT_MS);
    socket.on("connect", () => {
      socket.write("MSQUICK?\rSI?\r");
    });
    socket.on("data", (chunk) => {
      buf += chunk.toString("utf8");
      const parsed = parseDenonAvrBuffer(buf);
      if (parsed.quick !== undefined && parsed.input) finish();
    });
    socket.on("timeout", () => {
      const parsed = parseDenonAvrBuffer(buf);
      if (parsed.quick !== undefined || parsed.input) finish();
      else finish(new Error("denon avr socket timeout"));
    });
    socket.on("error", (err) => finish(err));
    socket.on("close", () => {
      if (!settled) {
        const parsed = parseDenonAvrBuffer(buf);
        if (parsed.quick !== undefined || parsed.input) finish();
        else finish(new Error("denon avr closed"));
      }
    });
  });
}
