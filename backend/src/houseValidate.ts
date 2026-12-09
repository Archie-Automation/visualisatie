import fs from "node:fs";
import path from "node:path";
import bcrypt from "bcryptjs";
import Ajv, { type ErrorObject } from "ajv";
import addFormats from "ajv-formats";
import type {
  HouseConfig,
  LutronButtonToKnxMapping,
  LutronHomeworksDevice,
  UniversalDevice,
  User
} from "./types";
import {
  effectiveIntercomReleaseMode,
  resolvedDoorbird
} from "./intercomReleaseMode";
import { walkDevices } from "./config";

const schemaPath = path.join(__dirname, "..", "..", "config", "house.schema.json");
const raw = fs.readFileSync(schemaPath, "utf-8");
const schemaJson = JSON.parse(raw) as object;

const ajv = new Ajv({ allErrors: true, strict: false });
addFormats(ajv);
const validate = ajv.compile(schemaJson);

export const MIN_USER_CODE_LENGTH = 4;

type UserLoginDraft = {
  id?: string;
  username?: string;
  password?: unknown;
};

/** Unique inlognaam + code (min. 4) for new accounts. Call before hashing. */
export function assertUserLoginCredentials(
  users: UserLoginDraft[] | undefined,
  previous: User[]
): string | null {
  if (!users) return null;
  const prevIds = new Set(previous.map((u) => u.id));
  const names = users.map((u) => (u.username ?? "").trim().toLowerCase());
  if (names.some((n) => !n)) {
    return "elke gebruiker heeft een inlognaam nodig";
  }
  if (new Set(names).size !== names.length) {
    return "inlognaam moet uniek zijn";
  }
  for (const u of users) {
    const name = (u.username ?? "").trim();
    const plain = u.password;
    if (typeof plain === "string" && plain.length > 0) {
      const low = plain.trim().toLowerCase();
      if (low === "admin" || low === "guest" || low === "gast") {
        return `wachtwoord van "${name}" mag niet het fabriekswachtwoord zijn`;
      }
    }
    if (
      typeof plain === "string" &&
      plain.length > 0 &&
      plain.length < MIN_USER_CODE_LENGTH
    ) {
      return `code van "${name}" moet minstens ${MIN_USER_CODE_LENGTH} tekens zijn`;
    }
    if (!u.id || !prevIds.has(u.id)) {
      if (typeof plain !== "string" || plain.length === 0) {
        return `gebruiker "${name}" heeft geen code`;
      }
    }
  }
  return null;
}

export function stripSchemaKey(data: unknown): unknown {
  if (typeof data !== "object" || data === null) return data;
  const o = { ...(data as Record<string, unknown>) };
  delete o.$schema;
  return o;
}

export function validateHouseJson(data: unknown):
  | { ok: true; data: HouseConfig }
  | { ok: false; errors: string[] } {
  const candidate = stripSchemaKey(data);
  const ok = validate(candidate);
  if (!ok) {
    const errors = (validate.errors ?? []).map(formatAjvError);
    return { ok: false, errors };
  }
  return { ok: true, data: candidate as HouseConfig };
}

function formatAjvError(e: ErrorObject): string {
  const at = e.instancePath || "/";
  return `${at} ${e.message ?? "invalid"}`.trim();
}

/**
 * Installer may send `password` (plain text) per user; hash server-side and remove
 * the field before schema validation (schema only knows passwordHash).
 */
export async function applyPlaintextPasswords(body: unknown): Promise<void> {
  if (typeof body !== "object" || body === null) return;
  const users = (body as Record<string, unknown>).users;
  if (!Array.isArray(users)) return;
  for (const item of users) {
    if (typeof item !== "object" || item === null) continue;
    const u = item as Record<string, unknown>;
    const plain = u.password;
    if (typeof plain === "string" && plain.length > 0) {
      u.passwordHash = await bcrypt.hash(plain, 10);
      delete u.password;
    }
    delete u.alarmPinSet;
    const alarmPin = u.alarmPin;
    delete u.alarmPin;
    if (typeof alarmPin === "string" && /^\d{4,8}$/.test(alarmPin.trim())) {
      u.alarmPinHash = await bcrypt.hash(alarmPin.trim(), 10);
    }
  }
}

/**
 * `pin` van een oude client wordt nog een hash. `clearPin` wist de huiscode.
 * `pin`, `pinSet` en `clearPin` gaan niet de schijf op.
 * Een lege `pinHash` is het sein voor merge: niet terugzetten.
 */
export async function applyKnxAlarmPin(body: unknown): Promise<void> {
  if (typeof body !== "object" || body === null) return;
  const alarm = (body as Record<string, unknown>).knxAlarm;
  if (typeof alarm !== "object" || alarm === null) return;
  const box = alarm as Record<string, unknown>;
  delete box.pinSet;
  const clear = box.clearPin === true;
  delete box.clearPin;
  const pin = box.pin;
  delete box.pin;
  if (clear) {
    box.pinHash = "";
    return;
  }
  if (typeof pin === "string" && pin.trim().length >= 4) {
    box.pinHash = await bcrypt.hash(pin.trim(), 10);
  }
}

/** Bewaar de bestaande hash als de installateur geen nieuwe code meestuurt. */
export function mergeKnxAlarmPin(incoming: HouseConfig, previous: HouseConfig): void {
  const next = incoming.knxAlarm;
  if (!next) return;
  if (next.pinHash === "") {
    delete next.pinHash;
    return;
  }
  const prev = previous.knxAlarm?.pinHash;
  if (next.pinHash || !prev) return;
  next.pinHash = prev;
}

/** Eén alarm. Het systeem dat net aan gaat, zet het andere uit. */
export function exclusiveAlarm(incoming: HouseConfig, previous: HouseConfig): void {
  const knxOn = incoming.knxAlarm?.enabled === true;
  const satelOn = incoming.satel?.enabled === true;
  if (!knxOn || !satelOn) return;
  const knxWas = previous.knxAlarm?.enabled === true;
  const satelWas = previous.satel?.enabled === true;
  if (satelOn && !satelWas && knxWas) {
    if (incoming.knxAlarm) incoming.knxAlarm.enabled = false;
    return;
  }
  incoming.satel = { ...(incoming.satel ?? {}), enabled: false };
}

/** Preserve bcrypt hashes when the installer omits or clears `passwordHash`. */
export function mergePasswordHashes(incoming: HouseConfig, previous: HouseConfig): void {
  const prevById = new Map((previous.users ?? []).map((u: User) => [u.id, u]));
  if (!incoming.users) return;
  for (const u of incoming.users) {
    if (!u.passwordHash?.trim()) {
      const old = prevById.get(u.id);
      if (old?.passwordHash) u.passwordHash = old.passwordHash;
    }
    if (!u.alarmPinHash?.trim()) {
      const old = prevById.get(u.id);
      if (old?.alarmPinHash) u.alarmPinHash = old.alarmPinHash;
    }
  }
}

export function assertUsersHaveHashes(cfg: HouseConfig): string | null {
  for (const u of cfg.users ?? []) {
    if (!u.passwordHash?.trim()) {
      return `gebruiker "${u.username}" heeft geen code`;
    }
  }
  return null;
}

/** Extra regels na JSON-schema (openhaard- en heater-standen zonder overlap). */
export function validateFireplaceSemantics(cfg: HouseConfig): string[] {
  const issues: string[] = [];
  walkDevices(cfg, (d) => {
    if (d.type === "universal") {
      validateHeaterLevel(d, issues);
      return;
    }
    if (d.type !== "fireplace") return;
    const flame = d.fireplace.flame;
    const sr = flame?.stepRanges;
    if (!sr || sr.length === 0) return;
    if (sr.length < 3 || sr.length > 4) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): flame.stepRanges moet 3 of 4 standen hebben.`
      );
      return;
    }
    if (flame?.steps != null && flame.steps !== sr.length) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): flame.steps (${flame.steps}) moet gelijk zijn aan het aantal stepRanges (${sr.length}).`
      );
    }
    for (let i = 0; i < sr.length; i++) {
      const r = sr[i];
      const a = Math.round(Number(r.min));
      const b = Math.round(Number(r.max));
      if (!Number.isFinite(a) || !Number.isFinite(b)) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): stap ${i + 1} heeft ongeldige min/max.`
        );
        return;
      }
      if (a < 0 || a > 100 || b < 0 || b > 100 || a > b) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): stap ${i + 1}: min/max moeten 0–100 zijn en min ≤ max.`
        );
        return;
      }
      if (r.write !== undefined && r.write !== null) {
        const w = Math.round(Number(r.write));
        if (!Number.isFinite(w) || w < 0 || w > 100) {
          issues.push(
            `Apparaat "${d.name}" (${d.id}): stap ${i + 1}: write moet 0–100 zijn.`
          );
          return;
        }
      }
    }
    for (let i = 0; i < sr.length - 1; i++) {
      const maxI = Math.round(Number(sr[i].max));
      const minN = Math.round(Number(sr[i + 1].min));
      if (maxI >= minN) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): vlam stap ${i + 1} en ${i + 2} — ` +
            `percent-banden overlappen of raken elkaar (max van stap ${i + 1} ` +
            `moet strikt kleiner zijn dan min van stap ${i + 2}).`
        );
        return;
      }
    }
  });
  return issues;
}

function validateHeaterLevel(d: UniversalDevice, issues: string[]): void {
  const level = d.universal.level;
  if (!level) return;
  const sr = level.stepRanges;
  if (!sr || sr.length < 3 || sr.length > 4) {
    issues.push(
      `Apparaat "${d.name}" (${d.id}): heater-standen moeten 3 of 4 zijn.`
    );
    return;
  }
  if (level.steps != null && level.steps !== sr.length) {
    issues.push(
      `Apparaat "${d.name}" (${d.id}): level.steps (${level.steps}) moet gelijk zijn aan het aantal standen (${sr.length}).`
    );
  }
  for (let i = 0; i < sr.length; i++) {
    const r = sr[i];
    const a = Math.round(Number(r.min));
    const b = Math.round(Number(r.max));
    if (!Number.isFinite(a) || !Number.isFinite(b) || a < 0 || a > 100 || b < 0 || b > 100 || a > b) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): heater-stand ${i + 1}: min/max moeten 0–100 zijn en min ≤ max.`
      );
      return;
    }
    if (r.write !== undefined && r.write !== null) {
      const w = Math.round(Number(r.write));
      if (!Number.isFinite(w) || w < 0 || w > 100) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): heater-stand ${i + 1}: write moet 0–100 zijn.`
        );
        return;
      }
    }
    if (level.scale === "volt_1_10" && a < 10) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): 1–10 V begint bij 10 % (1 V). Stand ${i + 1} heeft min ${a}.`
      );
      return;
    }
  }
  if (level.scale === "volt_1_10" && level.onPercent != null) {
    const onPct = Math.round(Number(level.onPercent));
    if (!Number.isFinite(onPct) || onPct < 10 || onPct > 100) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): 1–10 V: percentage bij aanzetten moet 10–100 zijn.`
      );
    }
  }
  for (let i = 0; i < sr.length - 1; i++) {
    const maxI = Math.round(Number(sr[i].max));
    const minN = Math.round(Number(sr[i + 1].min));
    if (maxI >= minN) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): heater-stand ${i + 1} en ${i + 2} overlappen.`
      );
      return;
    }
  }
}

export function validateRgbwWwSemantics(cfg: HouseConfig): string[] {
  const issues: string[] = [];
  walkDevices(cfg, (d) => {
    if (d.type !== "rgbw_ww") return;
    if (d.control === "lutron") return;
    const mode = d.rgbwWw.mode;
    const ga = d.ga;
    const pb = d.rgbwWw.payloadBytes;
    if (pb !== undefined && (!Number.isFinite(pb) || pb < 1 || pb > 14)) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): rgbwWw.payloadBytes moet tussen 1 en 14 liggen.`
      );
    }
    if (mode === "channels") {
      const anyCh = ga.r || ga.g || ga.b || ga.w || ga.ww || ga.cw;
      if (!anyCh) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): rgbw_ww channels-modus vereist minstens één GA (r/g/b/w/ww/cw).`
        );
      }
    } else if (mode === "composite") {
      if (!ga.composite?.trim()) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): rgbw_ww composite-modus vereist ga.composite.`
        );
      }
    } else if (mode === "rgb232") {
      if (!ga.rgb232?.trim()) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): rgbw_ww rgb232-modus vereist ga.rgb232.`
        );
      }
    } else if (mode === "rgbw251") {
      if (!ga.rgbw251?.trim()) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): rgbw_ww rgbw251-modus vereist ga.rgbw251 (DPT 251.600).`
        );
      }
    } else if (mode === "hsv") {
      if (!ga.hue?.trim() || !ga.sat?.trim() || !(ga.bright?.trim() || ga.dim_value?.trim())) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): rgbw_ww hsv-modus vereist ga.hue, ga.sat en ga.bright.`
        );
      }
    } else if (mode === "tunable_white") {
      const tw =
        d.rgbwWw.twControl ??
        (ga.ww || ga.cw
          ? "ww_cw"
          : ga.cct
            ? "cct_percent"
            : ga.kelvin_u16
              ? "kelvin_u16"
              : ga.kelvin
                ? "kelvin"
                : null);
      if (tw === "ww_cw" && !(ga.ww || ga.cw)) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): tunable_white ww_cw vereist ga.ww en/of ga.cw.`
        );
      } else if (tw === "cct_percent") {
        if (!ga.cct?.trim()) {
          issues.push(
            `Apparaat "${d.name}" (${d.id}): tunable_white cct_percent vereist ga.cct (DPT 5.001).`
          );
        }
        if (!(ga.bright?.trim() || ga.dim_value?.trim())) {
          issues.push(
            `Apparaat "${d.name}" (${d.id}): tunable_white cct_percent vereist ga.bright of ga.dim_value (helderheid %).`
          );
        }
      } else if (tw === "kelvin" && !ga.kelvin?.trim()) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): tunable_white kelvin vereist ga.kelvin (DPT 9.001).`
        );
      } else if (tw === "kelvin_u16") {
        if (!ga.kelvin_u16?.trim()) {
          issues.push(
            `Apparaat "${d.name}" (${d.id}): tunable_white kelvin_u16 vereist ga.kelvin_u16 (DPT 7.600).`
          );
        }
        if (!(ga.bright?.trim() || ga.dim_value?.trim())) {
          issues.push(
            `Apparaat "${d.name}" (${d.id}): tunable_white kelvin_u16 vereist ga.bright of ga.dim_value (helderheid %).`
          );
        }
      } else if (!tw) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): tunable_white vereist twControl of bijbehorende GA's.`
        );
      }
    }
  });
  return issues;
}

/** Intercom: RTSP/DTMF/belgroep + KNX-deuropen vs DoorBird. */
export function validateIntercomSemantics(cfg: HouseConfig): string[] {
  const issues: string[] = [];
  const groupIds = new Set((cfg.voip?.groups ?? []).map((g) => g.id));
  for (const d of cfg.intercoms ?? []) {
    const name = d.name?.trim() || d.id;
    const rtsp = d.intercom.rtsp?.trim() ?? "";
    if (rtsp && !/^rtsps?:\/\/\S+$/i.test(rtsp)) {
      issues.push(
        `Intercom "${name}": camerastream moet met rtsp:// of rtsps:// beginnen.`
      );
    }
    const dtmf = d.intercom.dtmfDigit;
    if (dtmf != null && String(dtmf).trim() !== "") {
      if (!/^[0-9A-D#*]$/i.test(String(dtmf).trim())) {
        issues.push(
          `Intercom "${name}": DTMF-code moet één teken zijn (0–9, #, * of A–D).`
        );
      }
    }
    const gid = d.intercom.ringGroupId?.trim();
    if (gid && !groupIds.has(gid)) {
      issues.push(`Intercom "${name}": belgroep bestaat niet.`);
    }
    const extra = d.intercom.ringButtons ?? [];
    const seenGroups = new Set<string>();
    if (gid) seenGroups.add(gid);
    extra.forEach((b, i) => {
      const extraId = b.ringGroupId?.trim() ?? "";
      const knop = i + 2;
      if (!extraId) {
        issues.push(`Intercom "${name}": belknop ${knop} heeft geen belgroep.`);
        return;
      }
      if (!groupIds.has(extraId)) {
        issues.push(
          `Intercom "${name}": belknop ${knop} verwijst naar een onbekende belgroep.`
        );
        return;
      }
      if (seenGroups.has(extraId)) {
        issues.push(
          `Intercom "${name}": belknop ${knop} gebruikt dezelfde belgroep als een eerdere knop.`
        );
        return;
      }
      seenGroups.add(extraId);
      const g = (cfg.voip?.groups ?? []).find((x) => x.id === extraId);
      if (!g?.ext?.trim()) {
        issues.push(
          `Intercom "${name}": belknop ${knop} heeft een belgroep zonder intern nummer. Sla eerst op.`
        );
      }
    });
    if (effectiveIntercomReleaseMode(d) === "http") {
      if (!d.intercom.httpRelease?.url?.trim()) {
        issues.push(`Intercom "${d.name}" (${d.id}): HTTP-deuropen URL ontbreekt.`);
      }
      continue;
    }
    if (effectiveIntercomReleaseMode(d) !== "doorbird") continue;
    if (resolvedDoorbird(d)) continue;
    issues.push(
      `Intercom "${d.name}" (${d.id}): DoorBird-login ontbreekt (IP + gebruiker + wachtwoord, of in de RTSP-URL).`
    );
  }
  return issues;
}

/** Indoor SIP: only created users, each account used once. */
export function validateVoipSemantics(cfg: HouseConfig): string[] {
  if (cfg.voip?.enabled !== true) return [];
  const issues: string[] = [];
  const users = cfg.users ?? [];
  const userById = new Map(users.map((u) => [u.id, u]));
  const seenUser = new Set<string>();
  const seenEp = new Set<string>();

  for (const ep of cfg.voip.endpoints ?? []) {
    const uid = ep.userId?.trim();
    if (!uid) {
      issues.push(`SIP-toestel "${ep.name}" (${ep.id}): geen gebruiker gekoppeld.`);
      continue;
    }
    if (!userById.has(uid)) {
      issues.push(
        `SIP-toestel "${ep.name}" (${ep.id}): gebruiker ${uid} bestaat niet.`
      );
      continue;
    }
    if (seenUser.has(uid)) {
      issues.push(
        `Gebruiker "${userById.get(uid)?.username ?? uid}" heeft meer dan één SIP-toestel.`
      );
    }
    seenUser.add(uid);
    seenEp.add(ep.id);
  }

  const seenSip = new Set<string>();
  for (const u of users) {
    const sid = u.sipEndpointId?.trim();
    if (!sid) continue;
    if (seenSip.has(sid)) {
      issues.push(`SIP-account ${sid} is aan meerdere gebruikers gekoppeld.`);
    }
    seenSip.add(sid);
    if (!seenEp.has(sid) && !(cfg.voip.endpoints ?? []).some((e) => e.id === sid)) {
      issues.push(
        `Gebruiker "${u.username}" verwijst naar onbekend SIP-toestel ${sid}.`
      );
    }
  }

  return issues;
}

const LUTRON_KNX_GA_RE = /^(\d{1,2})\/(\d{1,2})\/(\d{1,3})$/;

const LUTRON_KNX_ROLES = new Set([
  "switch",
  "dim_value",
  "byte",
  "percent",
  "temperature",
  "bit",
  "rgb232",
  "raw_bytes",
  "scene",
  "scene_number",
  "setpoint",
  "position",
  "dim_control",
  "up_down",
  "stop_step"
]);

function mergeLeapSecrets(incoming: HouseConfig, previous: HouseConfig): void {
  const prev = previous.lutron?.leap;
  if (!prev?.privateKey?.includes("PRIVATE KEY") || !prev.certificate?.includes("BEGIN CERTIFICATE")) {
    return;
  }
  if (!incoming.lutron) return;
  const next = incoming.lutron.leap;
  if (next?.privateKey?.includes("PRIVATE KEY")) return;
  incoming.lutron.leap = {
    paired: true,
    certificate: prev.certificate,
    privateKey: prev.privateKey,
    rootCertificate: prev.rootCertificate
  };
}

function mergeTelnetPassword(
  tel: { password?: string } | undefined,
  prevPw: string | undefined
): void {
  if (!tel) return;
  const pw = tel.password;
  if (pw != null && String(pw).trim() !== "") return;
  if (prevPw != null && String(prevPw).trim() !== "") {
    tel.password = prevPw;
  }
}

/** Telnet-wachtwoord en QSX-certificaat behouden als de app ze leeg terugstuurt. */
export function mergeLutronTelnetPasswords(incoming: HouseConfig, previous: HouseConfig): void {
  mergeTelnetPassword(incoming.lutron?.telnet, previous.lutron?.telnet?.password);
  mergeLeapSecrets(incoming, previous);

  const prevById = new Map<string, LutronHomeworksDevice>();
  walkDevices(previous, (d) => {
    if (d.type === "lutron_homeworks") prevById.set(d.id, d);
  });
  walkDevices(incoming, (d) => {
    if (d.type !== "lutron_homeworks") return;
    const tel = d.lutronHomeworks.telnet;
    mergeTelnetPassword(tel, prevById.get(d.id)?.lutronHomeworks.telnet?.password);
  });
}

export function validateLutronSemantics(cfg: HouseConfig): string[] {
  const issues: string[] = [];

  const hl = cfg.lutron;
  if (hl) {
    const tel = hl.telnet;
    const host = (tel?.host ?? hl.bridgeHost ?? "").trim();
    if (tel?.enabled && !host) {
      issues.push(
        "Lutron: telnet staat aan maar host ontbreekt (lutron.telnet.host of lutron.bridgeHost)."
      );
    }
    const maps = hl.buttonToKnx ?? [];
    const ids = new Set<string>();
    for (const m of maps) {
      validateLutronButtonMapping(issues, "Lutron (project)", m, ids);
    }
  }

  walkDevices(cfg, (d) => {
    if (d.type !== "lutron_homeworks") return;
    const lh = d.lutronHomeworks;
    const tel = lh.telnet;
    const host = (tel?.host ?? lh.bridgeHost ?? "").trim();
    if (tel?.enabled && !host) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): Lutron telnet staat aan maar host ontbreekt (telnet.host of bridgeHost).`
      );
    }
    const maps = lh.buttonToKnx ?? [];
    const ids = new Set<string>();
    for (const m of maps) {
      validateLutronButtonMapping(issues, `Apparaat "${d.name}" (${d.id})`, m, ids);
    }
  });
  return issues;
}

function validateLutronButtonMapping(
  issues: string[],
  ctx: string,
  m: LutronButtonToKnxMapping,
  ids: Set<string>
): void {
  if (!m.id?.trim()) {
    issues.push(`${ctx}: Lutron→KNX-mapping zonder id.`);
    return;
  }
  if (ids.has(m.id)) {
    issues.push(`${ctx}: dubbele Lutron-mapping id "${m.id}".`);
  }
  ids.add(m.id);
  if (!LUTRON_KNX_GA_RE.test(m.knx.ga)) {
    issues.push(`${ctx}, mapping "${m.id}": ongeldige KNX-GA "${m.knx.ga}".`);
  }
  if (m.knx.statusGa && !LUTRON_KNX_GA_RE.test(m.knx.statusGa)) {
    issues.push(`${ctx}, mapping "${m.id}": ongeldig statusadres "${m.knx.statusGa}".`);
  }
  const fn = m.function ?? "moment";
  if (!["moment", "dim_1", "dim_2", "shade_1", "shade_2"].includes(fn)) {
    issues.push(`${ctx}, mapping "${m.id}": onbekende knopfunctie "${fn}".`);
  } else if (fn === "dim_1" || fn === "dim_2") {
    if (!LUTRON_KNX_GA_RE.test(m.knx.dimGa ?? "")) {
      issues.push(`${ctx}, mapping "${m.id}": dimmen vereist een dim-groepsadres (DPT 3.007).`);
    }
  } else if (fn === "shade_1" || fn === "shade_2") {
    if (!LUTRON_KNX_GA_RE.test(m.knx.stopGa ?? "")) {
      issues.push(`${ctx}, mapping "${m.id}": zonwering vereist een stop/lamel-groepsadres (DPT 1.007).`);
    }
  } else {
    if (m.knx.send && !["value", "toggle", "pulse", "hold"].includes(m.knx.send)) {
      issues.push(`${ctx}, mapping "${m.id}": onbekend versturen "${m.knx.send}".`);
    }
    if ((m.knx.role === "dim_control" || m.knx.role === "up_down") && m.knx.send && m.knx.send !== "hold") {
      issues.push(`${ctx}, mapping "${m.id}": ${m.knx.role} hoort op indrukken en loslaten.`);
    }
    if (m.knx.role === "up_down" && !LUTRON_KNX_GA_RE.test(m.knx.stopGa ?? "")) {
      issues.push(`${ctx}, mapping "${m.id}": zonwering vasthouden vereist een stop-groepsadres.`);
    }
  }
  if (!LUTRON_KNX_ROLES.has(m.knx.role)) {
    issues.push(`${ctx}, mapping "${m.id}": KNX-rol "${m.knx.role}" is hier niet toegestaan.`);
  }
  if (m.knx.role === "raw_bytes" && !Array.isArray(m.knx.value)) {
    issues.push(`${ctx}, mapping "${m.id}": raw_bytes vereist value als byte-array.`);
  }
}

/** Lamp / zonwering met `control: "lutron"` en Lutron integration ID. */
export function validateLutronLoadOutputSemantics(cfg: HouseConfig): string[] {
  const issues: string[] = [];
  const homeworksById = new Map<string, LutronHomeworksDevice>();
  walkDevices(cfg, (d) => {
    if (d.type === "lutron_homeworks") homeworksById.set(d.id, d);
  });

  const houseHost = (cfg.lutron?.telnet?.host ?? cfg.lutron?.bridgeHost ?? "").trim();
  const leapPaired = Boolean(
    cfg.lutron?.leap?.privateKey?.includes("PRIVATE KEY") &&
      cfg.lutron?.leap?.certificate?.includes("BEGIN CERTIFICATE")
  );
  const houseEnabled = leapPaired || houseHost.length > 0;

  walkDevices(cfg, (d) => {
    if (
      d.type !== "light_switch" &&
      d.type !== "light_dimmer" &&
      d.type !== "shading" &&
      d.type !== "rgbw_ww"
    ) {
      return;
    }
    if (d.control !== "lutron") return;

    const iid =
      d.lutronIntegrationId != null
        ? Number(d.lutronIntegrationId)
        : d.lutronOutput?.integrationId != null
          ? Number(d.lutronOutput.integrationId)
          : NaN;

    if (!Number.isFinite(iid) || iid < 1) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): control=lutron vereist lutronIntegrationId (positief getal).`
      );
      return;
    }

    const legacyGw = d.lutronOutput?.homeworksDeviceId?.trim();
    if (legacyGw) {
      const hw = homeworksById.get(legacyGw);
      if (!hw) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): onbekend lutron_homeworks "${legacyGw}".`
        );
        return;
      }
      const tel = hw.lutronHomeworks.telnet;
      const host = (tel?.host ?? hw.lutronHomeworks.bridgeHost ?? "").trim();
      if (!tel?.enabled || !host) {
        issues.push(
          `Apparaat "${d.name}" (${d.id}): Lutron-gateway "${hw.name}" moet telnet.enabled en host hebben.`
        );
      }
    } else if (!houseEnabled) {
      issues.push(
        `Apparaat "${d.name}" (${d.id}): Lutron-apparaat vereist actieve koppeling onder Lutron Homeworks in technische configuratie.`
      );
    }
  });
  return issues;
}
