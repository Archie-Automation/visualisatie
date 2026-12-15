/**
 * Koppelcodes en refresh-tokens.
 *
 * - Alleen staff (eigenaar/installer) maakt een uitnodiging voor een bestaande
 *   gebruiker — ook vanaf een wandpaneel. Gewone users kunnen dat niet; een
 *   openbaar paneel zonder staff-login is dus geen inlogbalie.
 * - Code is eenmalig, 48 u geldig. Een nieuwe code voor dezelfde user trekt
 *   oudere openstaande codes in.
 * - Claim → access-JWT (24 u) + opaque refresh (1 jaar, schuivend).
 */
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import jwt from "jsonwebtoken";
import { getConfig } from "./config";
import { JWT_SECRET } from "./jwtSecret";
import { logger } from "./logger";
import { isUserEnabled, normalizeRole, type AppRole } from "./roles";
import type { TokenPayload } from "./auth";
import type { User } from "./types";

const ACCESS_TTL = process.env.ACCESS_TOKEN_TTL ?? "24h";
const REFRESH_DAYS = Number(process.env.REFRESH_TOKEN_DAYS ?? 365);
/** Uitnodiging: genoeg voor sms/WhatsApp, kort genoeg om lekken te beperken. */
const PAIR_TTL_MS = 48 * 60 * 60_000;

export type SessionKind = "phone" | "panel" | "web";

export interface SessionRecord {
  id: string;
  userId: string;
  username: string;
  tokenHash: string;
  device: string;
  /** phone = privé; panel = muur (geen invites); web = browser. */
  kind?: SessionKind;
  createdAt: string;
  lastUsedAt: string;
  expiresAt: string;
  revoked?: boolean;
  /** Cloud-uitnodiging die dit apparaat openzette. Weg bij afmelden. */
  gateId?: string;
}

interface GateGrant {
  id: string;
  /** unix ms; na deze tijd is de grant dood. */
  exp: number;
}

interface SessionStore {
  sessions: SessionRecord[];
  /** Levende cloud-grants (korte TTL). Legacy: string[] wordt gemigreerd. */
  gates: Array<string | GateGrant>;
}

interface PairCode {
  code: string;
  userId: string;
  createdBy: string;
  expiresAt: number;
  /** Sha256 van het ticket in de koppellink. Opent het cloud-adres in de browser. */
  gateTicketHash?: string;
  /** Ticket al één keer gebruikt voor een gate-cookie. */
  gateTicketConsumed?: boolean;
  /** Zelfde apparaat meenemen naar het cloudadres. Geen tweede sessie. */
  transferSessionId?: string;
}

/**
 * Cloud gate grant TTL (ms). De cookie mag lang meegaan: iPhone-web / PWA
 * moet het cloudadres opnieuw kunnen openen zonder elke 2 uur een nieuwe
 * koppellink. Intrekken = sessie afmelden (forgetGate).
 */
const GATE_GRANT_TTL_MS = REFRESH_DAYS * 86_400_000;

/** Zelfde duur voor Set-Cookie Max-Age (seconden). */
export const GATE_COOKIE_MAX_AGE_SEC = Math.floor(GATE_GRANT_TTL_MS / 1000);

const pairCodes = new Map<string, PairCode>();

function storePath(): string {
  const fromEnv = process.env.SESSIONS_STORE_PATH?.trim();
  if (fromEnv) return path.resolve(fromEnv);
  return path.join(process.cwd(), "data", "sessions.json");
}

let cache: SessionStore | null = null;

function normalizeGates(raw: unknown): GateGrant[] {
  if (!Array.isArray(raw)) return [];
  const now = Date.now();
  const out: GateGrant[] = [];
  for (const g of raw) {
    if (typeof g === "string" && g.length > 0) {
      // Legacy string → korte rest-TTL.
      out.push({ id: g, exp: now + 2 * 60 * 60_000 });
      continue;
    }
    if (g && typeof g === "object" && typeof (g as GateGrant).id === "string") {
      const id = (g as GateGrant).id;
      const exp = Number((g as GateGrant).exp);
      if (id && Number.isFinite(exp) && exp > now) out.push({ id, exp });
    }
  }
  return out;
}

function load(): SessionStore {
  if (cache) return cache;
  try {
    const raw = fs.readFileSync(storePath(), "utf-8");
    const parsed = JSON.parse(raw) as SessionStore;
    cache = {
      sessions: Array.isArray(parsed.sessions) ? parsed.sessions : [],
      gates: normalizeGates(parsed.gates)
    };
  } catch {
    cache = { sessions: [], gates: [] };
  }
  return cache;
}

function save(store: SessionStore): void {
  const p = storePath();
  fs.mkdirSync(path.dirname(p), { recursive: true });
  const tmp = `${p}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(store, null, 2) + "\n", {
    encoding: "utf-8",
    mode: 0o600
  });
  try {
    fs.chmodSync(tmp, 0o600);
  } catch {
    /* Windows / non-posix: best-effort */
  }
  fs.renameSync(tmp, p);
  try {
    fs.chmodSync(p, 0o600);
  } catch {
    /* ignore */
  }
  cache = store;
}

function sha256(s: string): string {
  return crypto.createHash("sha256").update(s).digest("hex");
}

const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

function randomCode(): string {
  const bytes = crypto.randomBytes(8);
  let s = "";
  for (let i = 0; i < 8; i++) s += CODE_ALPHABET[bytes[i] % CODE_ALPHABET.length];
  return `${s.slice(0, 4)}-${s.slice(4)}`;
}

function normalizeCode(raw: string): string {
  const s = raw.trim().toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (s.length !== 8) return raw.trim().toUpperCase();
  return `${s.slice(0, 4)}-${s.slice(4)}`;
}

function pruneCodes(): void {
  const now = Date.now();
  for (const [k, v] of pairCodes) if (v.expiresAt < now) pairCodes.delete(k);
}

export function parseSessionKind(raw: unknown): SessionKind | undefined {
  if (raw === "phone" || raw === "panel" || raw === "web") return raw;
  return undefined;
}

function inferSessionKind(device: string): SessionKind {
  const d = device.trim().toLowerCase();
  if (d.includes("panel") || d.includes("wandpaneel") || d.includes("wandtablet")) {
    return "panel";
  }
  if (
    d.includes("mozilla") ||
    d.includes("chrome") ||
    d.includes("safari") ||
    d.includes("firefox") ||
    d.includes("browser") ||
    d.startsWith("web")
  ) {
    return "web";
  }
  return "phone";
}

/** Levende sessie, of null. */
export function findLiveSession(sessionId: string | undefined | null): SessionRecord | null {
  if (!sessionId) return null;
  const rec = load().sessions.find((s) => s.id === sessionId);
  if (!rec || rec.revoked) return null;
  if (new Date(rec.expiresAt).getTime() <= Date.now()) return null;
  return rec;
}

export function sessionKindOf(sessionId: string | undefined | null): SessionKind | null {
  const rec = findLiveSession(sessionId);
  if (!rec) return null;
  return rec.kind ?? inferSessionKind(rec.device);
}

/** Markeer dit apparaat als telefoon / wandpaneel / browser. */
export function setSessionKind(sessionId: string, kind: SessionKind): boolean {
  const store = load();
  const rec = store.sessions.find((s) => s.id === sessionId && !s.revoked);
  if (!rec || new Date(rec.expiresAt).getTime() <= Date.now()) return false;
  rec.kind = kind;
  if (kind === "panel") {
    const label = rec.device.trim();
    if (!/wandpaneel|panel/i.test(label)) {
      rec.device = `Wandpaneel${label ? ` (${label})` : ""}`.slice(0, 64);
    }
  }
  rec.lastUsedAt = new Date().toISOString();
  save(store);
  return true;
}

/** Koppelcode voor [userId], aangemaakt door [createdBy]. */
export function createPairCode(
  userId: string,
  createdBy: string,
  transferSessionId?: string
): { code: string; expiresAt: number; gateTicket: string } {
  pruneCodes();
  // Eén openstaande uitnodiging per gebruiker (transfers apart).
  if (!transferSessionId) {
    for (const [k, v] of pairCodes) {
      if (v.userId === userId && !v.transferSessionId) pairCodes.delete(k);
    }
  }
  let code = randomCode();
  while (pairCodes.has(code)) code = randomCode();
  const expiresAt = Date.now() + PAIR_TTL_MS;
  const gateTicket = crypto.randomBytes(32).toString("base64url");
  pairCodes.set(code, {
    code,
    userId,
    createdBy,
    expiresAt,
    gateTicketHash: sha256(gateTicket),
    transferSessionId
  });
  return { code, expiresAt, gateTicket };
}

/** Ticket uit een koppellink, geldig zolang die code nog niet ingewisseld of verlopen is. */
export function gateTicketValid(ticket: string): boolean {
  if (!ticket || ticket.length < 20) return false;
  pruneCodes();
  const h = sha256(ticket);
  for (const pc of pairCodes.values()) {
    if (pc.gateTicketHash === h && !pc.gateTicketConsumed) return true;
  }
  return false;
}

/** Eén grant per ticket: markeert ticket als gebruikt. */
export function consumeGateTicket(ticket: string): boolean {
  if (!gateTicketValid(ticket)) return false;
  const h = sha256(ticket);
  for (const pc of pairCodes.values()) {
    if (pc.gateTicketHash === h && !pc.gateTicketConsumed) {
      pc.gateTicketConsumed = true;
      return true;
    }
  }
  return false;
}

function findUser(userId: string): User | undefined {
  return (getConfig().users ?? []).find((u) => u.id === userId);
}

function signAccess(user: User, sessionId: string): string {
  const payload: TokenPayload = {
    sub: user.id,
    username: user.username,
    role: normalizeRole(user.role) as AppRole,
    sid: sessionId
  };
  return jwt.sign(payload, JWT_SECRET, {
    algorithm: "HS256",
    expiresIn: ACCESS_TTL as jwt.SignOptions["expiresIn"]
  });
}

const revokedListeners = new Set<(ids: string[]) => void>();

/** Websocket sluit de verbinding van een afgemeld apparaat meteen. */
export function onSessionsRevoked(fn: (ids: string[]) => void): void {
  revokedListeners.add(fn);
}

function emitRevoked(ids: string[]): void {
  if (!ids.length) return;
  for (const fn of revokedListeners) fn(ids);
}

function pruneOrphanGates(store: SessionStore): void {
  const now = Date.now();
  const liveSessionGates = new Set(
    store.sessions.filter((s) => !s.revoked && s.gateId).map((s) => s.gateId as string)
  );
  store.gates = normalizeGates(store.gates).filter((g) => {
    if (g.exp <= now) return false;
    // Orphan: verlopen of geen sessie meer én ouder dan TTL-rest — drop.
    if (!liveSessionGates.has(g.id) && g.exp < now + 60_000) {
      // Keep until natural exp unless clearly stale without session.
    }
    return true;
  });
}

/** Cookie-id van een geopende koppellink. Zonder dit blijft het cloudadres dicht. */
export function rememberGate(gid: string): void {
  if (!gid) return;
  const store = load();
  pruneOrphanGates(store);
  const gates = normalizeGates(store.gates);
  if (gates.some((g) => g.id === gid)) {
    store.gates = gates;
    save(store);
    return;
  }
  gates.push({ id: gid, exp: Date.now() + GATE_GRANT_TTL_MS });
  store.gates = gates;
  save(store);
}

export function gateGrantLive(gid: string | undefined | null): boolean {
  if (!gid) return false;
  const store = load();
  const now = Date.now();
  // Nog een actieve sessie met deze gate → cloud blijft open (iPhone PWA).
  const bound = store.sessions.some(
    (s) =>
      !s.revoked &&
      s.gateId === gid &&
      new Date(s.expiresAt).getTime() > now
  );
  if (bound) return true;
  const gates = normalizeGates(store.gates);
  const hit = gates.find((g) => g.id === gid && g.exp > now);
  if (gates.length !== store.gates.length) {
    store.gates = gates;
    save(store);
  }
  return !!hit;
}

export function forgetGate(gid: string): void {
  const store = load();
  const gates = normalizeGates(store.gates);
  const next = gates.filter((g) => g.id !== gid);
  if (next.length === gates.length) return;
  store.gates = next;
  save(store);
}

function releaseGate(store: SessionStore, gid: string | undefined): void {
  if (!gid) return;
  const still = store.sessions.some((s) => !s.revoked && s.gateId === gid);
  if (still) return;
  store.gates = normalizeGates(store.gates).filter((g) => g.id !== gid);
}

/** Access-token hoort bij een levende sessie. Oude tokens zonder sessie zijn dicht. */
export function sessionLive(sessionId: string | undefined | null): boolean {
  if (!sessionId) return false;
  const rec = load().sessions.find((s) => s.id === sessionId);
  if (!rec || rec.revoked) return false;
  return new Date(rec.expiresAt).getTime() > Date.now();
}

function publicUser(user: User): Omit<User, "passwordHash"> {
  const { passwordHash: _ph, alarmPinHash: _alarmPin, alarmPinSet: _alarmSet, ...rest } = user;
  return { ...rest, role: normalizeRole(user.role), enabled: isUserEnabled(user) };
}

export interface IssuedSession {
  accessToken: string;
  refreshToken: string;
  user: Omit<User, "passwordHash">;
  sessionId: string;
}

function issue(
  user: User,
  device: string,
  gateId?: string,
  kind?: SessionKind
): IssuedSession {
  const store = load();
  const refreshToken = crypto.randomBytes(32).toString("base64url");
  const now = new Date();
  const deviceLabel = device.slice(0, 64);
  const rec: SessionRecord = {
    id: crypto.randomBytes(6).toString("hex"),
    userId: user.id,
    username: user.username,
    tokenHash: sha256(refreshToken),
    device: deviceLabel,
    kind: kind ?? inferSessionKind(deviceLabel),
    createdAt: now.toISOString(),
    lastUsedAt: now.toISOString(),
    expiresAt: new Date(now.getTime() + REFRESH_DAYS * 86_400_000).toISOString(),
    gateId: gateId || undefined
  };
  store.sessions.push(rec);
  enforceSessionCap(store, user.id);
  // Oude/ingetrokken sessies opruimen.
  const cutoff = Date.now();
  store.sessions = store.sessions.filter(
    (s) => !s.revoked && new Date(s.expiresAt).getTime() > cutoff
  );
  save(store);
  return {
    accessToken: signAccess(user, rec.id),
    refreshToken,
    user: publicUser(user),
    sessionId: rec.id
  };
}

/** Zelfde sessie naar het cloudadres. Geen tweede apparaat in de lijst. */
function adoptSession(sessionId: string, device: string, gateId?: string): IssuedSession | null {
  const store = load();
  const rec = store.sessions.find((s) => s.id === sessionId && !s.revoked);
  if (!rec || new Date(rec.expiresAt).getTime() <= Date.now()) return null;
  const user = findUser(rec.userId);
  if (!user || !isUserEnabled(user)) return null;
  const previousGate = rec.gateId;
  const refreshToken = crypto.randomBytes(32).toString("base64url");
  const now = new Date();
  rec.tokenHash = sha256(refreshToken);
  rec.lastUsedAt = now.toISOString();
  rec.expiresAt = new Date(now.getTime() + REFRESH_DAYS * 86_400_000).toISOString();
  const nextDevice = device.trim().slice(0, 64);
  if (nextDevice) rec.device = nextDevice;
  if (gateId) rec.gateId = gateId;
  if (previousGate && previousGate !== rec.gateId) releaseGate(store, previousGate);
  save(store);
  return {
    accessToken: signAccess(user, rec.id),
    refreshToken,
    user: publicUser(user),
    sessionId: rec.id
  };
}

/** Koppelcode inwisselen. Null = ongeldig/verlopen/gebruiker uit. */
export function claimPairCode(
  rawCode: string,
  device: string,
  gateId?: string,
  kind?: SessionKind
): IssuedSession | null {
  pruneCodes();
  const code = normalizeCode(rawCode ?? "");
  const pc = pairCodes.get(code);
  if (!pc) return null;
  pairCodes.delete(code);
  if (pc.transferSessionId) {
    const moved = adoptSession(pc.transferSessionId, device || "telefoon", gateId);
    if (moved) logger.info({ user: moved.user.username, device, session: moved.sessionId }, "cloudadres geopend");
    return moved;
  }
  const user = findUser(pc.userId);
  if (!user || !isUserEnabled(user)) return null;
  // Uitnodiging is voor een privé-apparaat — nooit stilzwijgend als paneel.
  const claimKind: SessionKind = kind === "web" ? "web" : "phone";
  logger.info({ user: user.username, device, by: pc.createdBy, kind: claimKind }, "apparaat gekoppeld");
  return issue(user, device || "telefoon", gateId, claimKind);
}

/** Sessie na wachtwoord-login (zelfde refresh-mechanisme als koppelen). */
export function issueSessionForUser(
  userId: string,
  device: string,
  gateId?: string,
  kind?: SessionKind
): IssuedSession | null {
  const user = findUser(userId);
  if (!user || !isUserEnabled(user)) return null;
  return issue(user, device || "app", gateId, kind);
}

const MAX_SESSIONS_PER_USER = 20;

/** Cap: oudste levende sessies intrekken als de limiet wordt overschreden. */
function enforceSessionCap(store: SessionStore, userId: string): void {
  const live = store.sessions
    .filter((s) => s.userId === userId && !s.revoked)
    .sort((a, b) => a.lastUsedAt.localeCompare(b.lastUsedAt));
  while (live.length > MAX_SESSIONS_PER_USER) {
    const oldest = live.shift();
    if (!oldest) break;
    oldest.revoked = true;
    releaseGate(store, oldest.gateId);
    emitRevoked([oldest.id]);
  }
}

/** Nieuw access-token + geroteerd refresh-token; verlengt de sessie schuivend. */
export function refreshAccess(
  refreshToken: string,
  device?: string
): {
  accessToken: string;
  refreshToken: string;
  user: Omit<User, "passwordHash">;
  sessionId: string;
} | null {
  if (!refreshToken || refreshToken.length < 20) return null;
  const store = load();
  const h = sha256(refreshToken);
  const rec = store.sessions.find((s) => s.tokenHash === h && !s.revoked);
  if (!rec) return null;
  if (new Date(rec.expiresAt).getTime() < Date.now()) return null;
  const user = findUser(rec.userId);
  if (!user || !isUserEnabled(user)) return null;
  const now = new Date();
  const nextRefresh = crypto.randomBytes(32).toString("base64url");
  rec.tokenHash = sha256(nextRefresh);
  rec.lastUsedAt = now.toISOString();
  rec.expiresAt = new Date(now.getTime() + REFRESH_DAYS * 86_400_000).toISOString();
  const nextDevice = device?.trim().slice(0, 64);
  if (nextDevice) rec.device = nextDevice;
  save(store);
  return {
    accessToken: signAccess(user, rec.id),
    refreshToken: nextRefresh,
    user: publicUser(user),
    sessionId: rec.id
  };
}

export function revokeRefreshToken(refreshToken: string): boolean {
  const store = load();
  const h = sha256(refreshToken);
  const rec = store.sessions.find((s) => s.tokenHash === h);
  if (!rec || rec.revoked) return false;
  rec.revoked = true;
  releaseGate(store, rec.gateId);
  save(store);
  emitRevoked([rec.id]);
  return true;
}

export function revokeSession(sessionId: string, userId: string | null): boolean {
  const store = load();
  const rec = store.sessions.find((s) => s.id === sessionId && (userId === null || s.userId === userId));
  if (!rec || rec.revoked) return false;
  rec.revoked = true;
  releaseGate(store, rec.gateId);
  save(store);
  emitRevoked([rec.id]);
  return true;
}

/**
 * Alle apparaten van een gebruiker afmelden (wachtwoord gewijzigd, gebruiker
 * verwijderd). [keepSessionId] blijft staan, zodat wie zijn eigen wachtwoord
 * wijzigt niet van zijn huidige telefoon wordt gegooid.
 */
export function revokeAllForUser(userId: string, keepSessionId?: string | null): number {
  const store = load();
  const ids: string[] = [];
  for (const s of store.sessions) {
    if (s.userId !== userId || s.revoked) continue;
    if (keepSessionId && s.id === keepSessionId) continue;
    s.revoked = true;
    ids.push(s.id);
  }
  if (!ids.length) return 0;
  for (const s of store.sessions) {
    if (ids.includes(s.id)) releaseGate(store, s.gateId);
  }
  save(store);
  emitRevoked(ids);
  return ids.length;
}

export function listSessions(userId: string | null): Array<Omit<SessionRecord, "tokenHash">> {
  const store = load();
  return store.sessions
    .filter((s) => !s.revoked && (userId === null || s.userId === userId))
    .map(({ tokenHash: _h, ...rest }) => rest);
}
