/**
 * Login brute-force rem: per peer + username.
 * In-memory; na herstart leeg (bewust — geen gedeelde store nodig).
 */
const WINDOW_MS = 15 * 60_000;
const MAX_ATTEMPTS = 10;

interface Bucket {
  fails: number;
  firstAt: number;
  blockedUntil: number;
}

const buckets = new Map<string, Bucket>();

function key(peer: string, username: string): string {
  return `${peer}|${username.trim().toLowerCase()}`;
}

function prune(now: number): void {
  if (buckets.size < 500) return;
  for (const [k, b] of buckets) {
    if (b.blockedUntil < now && now - b.firstAt > WINDOW_MS) buckets.delete(k);
  }
}

export function loginAllowed(peer: string, username: string): boolean {
  const now = Date.now();
  prune(now);
  const b = buckets.get(key(peer, username));
  if (!b) return true;
  if (b.blockedUntil > now) return false;
  if (now - b.firstAt > WINDOW_MS) {
    buckets.delete(key(peer, username));
    return true;
  }
  return b.fails < MAX_ATTEMPTS;
}

export function loginFailed(peer: string, username: string): void {
  const now = Date.now();
  const k = key(peer, username);
  const b = buckets.get(k);
  if (!b || now - b.firstAt > WINDOW_MS) {
    buckets.set(k, { fails: 1, firstAt: now, blockedUntil: 0 });
    return;
  }
  b.fails += 1;
  if (b.fails >= MAX_ATTEMPTS) {
    b.blockedUntil = now + WINDOW_MS;
  }
}

export function loginSucceeded(peer: string, username: string): void {
  buckets.delete(key(peer, username));
}

/** Test / diagnostics. */
export function _resetLoginRateLimit(): void {
  buckets.clear();
}
