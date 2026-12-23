/**
 * Cached alarm status for house logics (Satel poll + knxAlarm snapshot).
 * Conditions fail closed when status is unknown.
 */
import { getConfig } from "./config";
import { knxAlarmStatus, onKnxAlarm, type KnxAlarmMode } from "./knxAlarm";
import { logger } from "./logger";
import type { LogicAlarmState, LogicTrigger } from "./types";

const SATEL_URL = (process.env.SATEL_URL ?? "http://127.0.0.1:8001").replace(
  /\/+$/,
  ""
);
/** Faster than the old 2 s poll so short Satel entry/exit windows are not skipped. */
const POLL_MS = 400;

export type AlarmSource = "satel" | "knxAlarm" | "any";

export type AlarmSnapshot = {
  /** Overall simplified state for knxAlarm / any. */
  state: LogicAlarmState | "unknown";
  /** Satel partition number → state. */
  satelPartitions: Map<number, LogicAlarmState>;
  /** Satel partition number → armed_mode (0–3) while armed/exit. */
  satelArmModes: Map<number, number>;
  knxAlarm: LogicAlarmState | "unknown";
  knxMode: KnxAlarmMode | null;
};

type Listener = (prev: AlarmSnapshot, next: AlarmSnapshot) => void;

let started = false;
let pollTimer: NodeJS.Timeout | null = null;
let pollInFlight = false;
let unsubKnx: (() => void) | null = null;
const listeners = new Set<Listener>();

let current: AlarmSnapshot = {
  state: "unknown",
  satelPartitions: new Map(),
  satelArmModes: new Map(),
  knxAlarm: "unknown",
  knxMode: null
};

export function getAlarmSnapshot(): AlarmSnapshot {
  return current;
}

export function onAlarmLogicChange(cb: Listener): () => void {
  listeners.add(cb);
  return () => listeners.delete(cb);
}

export function startAlarmLogicStatus(): void {
  if (started) return;
  started = true;
  refreshKnx();
  unsubKnx = onKnxAlarm(() => {
    const prev = cloneSnap(current);
    refreshKnx();
    emitIfChanged(prev, current);
  });
  void pollSatel();
  pollTimer = setInterval(() => {
    void pollSatel();
  }, POLL_MS);
}

export function stopAlarmLogicStatus(): void {
  started = false;
  if (pollTimer) clearInterval(pollTimer);
  pollTimer = null;
  unsubKnx?.();
  unsubKnx = null;
}

/** True when the requested alarm condition matches the cache. */
export function alarmConditionMet(opts: {
  source?: AlarmSource;
  partition?: number;
  state: LogicAlarmState;
  armMode?: number;
  knxMode?: "aanwezig" | "afwezig";
}): boolean {
  const source = opts.source ?? "any";
  const snap = current;

  if (source === "knxAlarm" || (source === "any" && !satelEnabled())) {
    if (snap.knxAlarm !== opts.state) return false;
    if (
      opts.state === "armed" &&
      opts.knxMode != null &&
      snap.knxMode !== opts.knxMode
    ) {
      return false;
    }
    return true;
  }

  if (source === "satel" || source === "any") {
    if (opts.partition != null) {
      const st = snap.satelPartitions.get(opts.partition);
      if (st == null || st !== opts.state) return false;
      if (
        (opts.state === "armed" || opts.state === "exit") &&
        opts.armMode != null
      ) {
        return snap.satelArmModes.get(opts.partition) === opts.armMode;
      }
      return true;
    }
    if (snap.satelPartitions.size === 0) {
      if (source === "any") {
        if (snap.knxAlarm !== opts.state) return false;
        if (
          opts.state === "armed" &&
          opts.knxMode != null &&
          snap.knxMode !== opts.knxMode
        ) {
          return false;
        }
        return true;
      }
      return false;
    }
    for (const [num, st] of snap.satelPartitions) {
      if (st !== opts.state) continue;
      if (
        (opts.state === "armed" || opts.state === "exit") &&
        opts.armMode != null
      ) {
        if (snap.satelArmModes.get(num) === opts.armMode) return true;
        continue;
      }
      return true;
    }
    return false;
  }
  return false;
}

function satelEnabled(): boolean {
  return getConfig().satel?.enabled === true;
}

/** Satel-only overall — negeert KNX, anders blijft “armed” hangen na Satel-uit. */
export function satelOverall(
  parts: Map<number, LogicAlarmState>
): LogicAlarmState | "unknown" {
  if (parts.size === 0) return "unknown";
  for (const st of parts.values()) if (st === "alarm") return "alarm";
  for (const st of parts.values()) if (st === "entry") return "entry";
  for (const st of parts.values()) if (st === "exit") return "exit";
  for (const st of parts.values()) if (st === "armed") return "armed";
  return "disarmed";
}

/** Rising edge into the requested alarm state. Exported for unit tests. */
/**
 * First observation after a server start is not a real transition:
 * Satel partitions appear from an empty cache, and KNX alarm leaves `unknown`.
 */
export function alarmStartupChange(
  prev: AlarmSnapshot,
  next: AlarmSnapshot,
  primed: { satel: boolean; knx: boolean }
): boolean {
  const satelStartup =
    !primed.satel &&
    prev.satelPartitions.size === 0 &&
    next.satelPartitions.size > 0;
  const knxStartup =
    !primed.knx && prev.knxAlarm === "unknown" && next.knxAlarm !== "unknown";
  return satelStartup || knxStartup;
}

export function alarmEdge(
  tr: Extract<LogicTrigger, { kind: "alarm" }>,
  prev: AlarmSnapshot,
  next: AlarmSnapshot,
  satelOn = satelEnabled()
): boolean {
  const source = tr.source ?? "any";

  if (source === "knxAlarm") {
    return prev.knxAlarm !== tr.state && next.knxAlarm === tr.state;
  }

  // Geen Satel-partities (uit of nog geen poll) → KNX voor source any.
  if (source === "any" && (!satelOn || next.satelPartitions.size === 0)) {
    return prev.knxAlarm !== tr.state && next.knxAlarm === tr.state;
  }

  if (tr.partition != null) {
    const p = prev.satelPartitions.get(tr.partition);
    const n = next.satelPartitions.get(tr.partition);
    return n === tr.state && p !== tr.state;
  }

  // Satel huisstatus (zonder KNX-merge) — betrouwbaar voor aan/uit.
  if (satelOn && next.satelPartitions.size > 0) {
    const prevO = satelOverall(prev.satelPartitions);
    const nextO = satelOverall(next.satelPartitions);
    if (
      prevO !== "unknown" &&
      nextO !== "unknown" &&
      nextO === tr.state &&
      prevO !== tr.state
    ) {
      return true;
    }
  }

  // Één partitie die de doelstatus nieuw bereikt.
  // "Ingeschakeld" niet afvuren zolang een andere partitie nog in uitloop staat:
  // die uitloop is de inschakeling die nog niet klaar is.
  for (const [num, st] of next.satelPartitions) {
    if (st !== tr.state) continue;
    if (prev.satelPartitions.get(num) !== tr.state) {
      if (tr.state === "armed") {
        let anyExit = false;
        for (const other of next.satelPartitions.values()) {
          if (other === "exit") anyExit = true;
        }
        if (anyExit) return false;
      }
      return true;
    }
  }

  if (source === "any") {
    return prev.knxAlarm !== tr.state && next.knxAlarm === tr.state;
  }
  return false;
}

function refreshKnx(): void {
  try {
    const s = knxAlarmStatus();
    if (!s.enabled) {
      current = {
        ...current,
        knxAlarm: "unknown",
        knxMode: null,
        state: mergeOverall(current.satelPartitions, "unknown")
      };
      return;
    }
    const knx: LogicAlarmState =
      s.phase === "alarm"
        ? "alarm"
        : s.phase === "exit"
          ? "exit"
          : s.phase === "entry"
            ? "entry"
            : s.phase === "armed"
              ? "armed"
              : "disarmed";
    current = {
      ...current,
      knxAlarm: knx,
      knxMode:
        knx === "armed" || knx === "alarm" || knx === "exit" ? s.mode : null,
      state: mergeOverall(current.satelPartitions, knx)
    };
  } catch {
    current = {
      ...current,
      knxAlarm: "unknown",
      knxMode: null,
      state: mergeOverall(current.satelPartitions, "unknown")
    };
  }
}

async function pollSatel(): Promise<void> {
  if (pollInFlight) return;
  pollInFlight = true;
  try {
    await pollSatelOnce();
  } finally {
    pollInFlight = false;
  }
}

async function pollSatelOnce(): Promise<void> {
  if (!satelEnabled()) {
    const prev = cloneSnap(current);
    if (current.satelPartitions.size > 0 || current.satelArmModes.size > 0) {
      current = {
        ...current,
        satelPartitions: new Map(),
        satelArmModes: new Map(),
        state: mergeOverall(new Map(), current.knxAlarm)
      };
      emitIfChanged(prev, current);
    }
    return;
  }
  try {
    const res = await fetch(`${SATEL_URL}/satel/status`, {
      signal: AbortSignal.timeout(2500)
    });
    if (!res.ok) return;
    const body = (await res.json()) as {
      partitions?: Array<{
        number?: number;
        state?: string;
        armed_mode?: number | null;
        exit_final?: boolean;
      }>;
    };
    const map = new Map<number, LogicAlarmState>();
    const modes = new Map<number, number>();
    for (const p of body.partitions ?? []) {
      const n = p.number;
      if (n == null) continue;
      let st = mapSatelState(p.state);
      // Last 10 s of exit: some panels only set exit_final while state lags.
      if (
        p.exit_final === true &&
        st !== "alarm" &&
        st !== "entry"
      ) {
        st = "exit";
      }
      map.set(n, st);
      if (
        (st === "armed" || st === "alarm" || st === "exit") &&
        typeof p.armed_mode === "number" &&
        Number.isFinite(p.armed_mode)
      ) {
        modes.set(n, Math.trunc(p.armed_mode));
      }
    }
    const prev = cloneSnap(current);
    current = {
      satelPartitions: map,
      satelArmModes: modes,
      knxAlarm: current.knxAlarm,
      knxMode: current.knxMode,
      state: mergeOverall(map, current.knxAlarm)
    };
    emitIfChanged(prev, current);
  } catch (err) {
    logger.debug({ err }, "alarmLogicStatus: satel poll failed");
  }
}

/** Map Satel partition state string → logic alarm state. Exported for unit tests. */
export function mapSatelState(raw: string | undefined): LogicAlarmState {
  const s = (raw ?? "").toLowerCase().replace(/-/g, "_");
  // Exacte Satel-labels eerst. Let op: "disarmed".includes("armed") === true,
  // dus nooit alleen op substring "armed" matchen vóór disarmed.
  if (s === "disarmed" || s.includes("disarm")) return "disarmed";
  if (s.includes("fire") && s.includes("alarm")) return "alarm";
  if (s === "alarm" || (s.includes("alarm") && !s.includes("delay"))) {
    return "alarm";
  }
  if (s === "exit_delay" || s === "exit" || s.includes("exit")) return "exit";
  if (s === "entry_delay" || s === "entry" || s.includes("entry")) {
    return "entry";
  }
  if (s === "armed" || /(^|_)armed$/.test(s) || s.startsWith("armed_")) {
    return "armed";
  }
  return "disarmed";
}

function mergeOverall(
  satel: Map<number, LogicAlarmState>,
  knx: LogicAlarmState | "unknown"
): LogicAlarmState | "unknown" {
  for (const st of satel.values()) {
    if (st === "alarm") return "alarm";
  }
  for (const st of satel.values()) {
    if (st === "entry") return "entry";
  }
  for (const st of satel.values()) {
    if (st === "exit") return "exit";
  }
  for (const st of satel.values()) {
    if (st === "armed") return "armed";
  }
  if (
    knx === "alarm" ||
    knx === "entry" ||
    knx === "exit" ||
    knx === "armed"
  ) {
    return knx;
  }
  if (satel.size > 0) return "disarmed";
  return knx;
}

function cloneSnap(s: AlarmSnapshot): AlarmSnapshot {
  return {
    state: s.state,
    knxAlarm: s.knxAlarm,
    knxMode: s.knxMode,
    satelPartitions: new Map(s.satelPartitions),
    satelArmModes: new Map(s.satelArmModes)
  };
}

function emitIfChanged(prev: AlarmSnapshot, next: AlarmSnapshot): void {
  if (!alarmSnapChanged(prev, next)) return;
  for (const cb of listeners) {
    try {
      cb(prev, next);
    } catch (err) {
      logger.debug({ err }, "alarmLogicStatus listener failed");
    }
  }
}

function alarmSnapChanged(a: AlarmSnapshot, b: AlarmSnapshot): boolean {
  if (
    a.state !== b.state ||
    a.knxAlarm !== b.knxAlarm ||
    a.knxMode !== b.knxMode
  ) {
    return true;
  }
  if (a.satelPartitions.size !== b.satelPartitions.size) return true;
  if (a.satelArmModes.size !== b.satelArmModes.size) return true;
  for (const [k, v] of a.satelPartitions) {
    if (b.satelPartitions.get(k) !== v) return true;
  }
  for (const [k, v] of a.satelArmModes) {
    if (b.satelArmModes.get(k) !== v) return true;
  }
  return false;
}
