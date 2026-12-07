// Time + astro scheduler. Computes the next trigger for every enabled
// schedule and fires its action. Uses `suncalc` for sunrise/sunset. All
// clock math is done in the project's configured IANA time zone so DST
// transitions don't accidentally fire scenes twice.
//
// We don't try to be a cron replacement — schedules here fire at most
// once per day per entry. That matches the user-facing mental model
// ("every weekday at sunset") and keeps the engine tiny.

import * as SunCalc from "suncalc";
import { logger } from "./logger";
import { findScene, getConfig, updateConfig } from "./config";
import { runScene } from "./scenes";
import { scheduleConditionsMet } from "./scheduleConditions";
import type { KnxBus } from "./knxBus";
import type { MediaManager } from "./media/manager";
import type {
  Schedule,
  ScheduleAction,
  ScheduleGuard,
  ScheduleTrigger,
  SceneAction,
  HouseConfig
} from "./types";

export type RescheduleOpts = {
  /**
   * Always attempt catch-up for these ids when they are enabled after this
   * pass (logic aanzetten), zelfs als wasEnabled al true leek.
   */
  forceCatchUpIds?: string[];
};

export interface SchedulerHandle {
  /** Rebuild the timer table from the current config. Call after writes. */
  reschedule(opts?: RescheduleOpts): void;
  /** Run a single schedule right now, ignoring its trigger. */
  runNow(id: string): Promise<void>;
  stop(): void;
}

let activeScheduler: SchedulerHandle | null = null;

/** Called from logic steps after flipping `schedule.enabled`. */
export function scheduleReschedule(opts?: RescheduleOpts): void {
  activeScheduler?.reschedule(opts);
}

export function startScheduler(bus: KnxBus, media: MediaManager): SchedulerHandle {
  /** Map from schedule id → its outstanding timeout handle. */
  const timers = new Map<string, NodeJS.Timeout>();
  /** Last known enabled flag — catch-up on false→true; boot handled apart. */
  const wasEnabled = new Map<string, boolean>();
  let bootCatchUpDone = false;
  let stopped = false;

  function clearTimers() {
    for (const t of timers.values()) clearTimeout(t);
    timers.clear();
  }

  function scheduleOne(s: Schedule) {
    if (!s.enabled) return;
    const cfg = getConfig();
    const next = nextFireTime(s.trigger, cfg, new Date());
    if (!next) {
      logger.debug({ id: s.id }, "schedule: no next fire time");
      return;
    }
    const delayMs = next.getTime() - Date.now();
    if (delayMs <= 0) return;
    // `setTimeout` is capped at ~24.8 days on Node, so we're safe here.
    const handle = setTimeout(async () => {
      timers.delete(s.id);
      try {
        const live = getScheduleById(s.id) ?? s;
        if (!scheduleConditionsMet(live, bus, getConfig())) {
          logger.info(
            { id: live.id, name: live.name },
            "schedule skipped: condition not met"
          );
        } else {
          await fire(live, bus, media);
          markRan(live.id);
        }
      } catch (err) {
        logger.warn({ err, id: s.id }, "schedule fire failed");
      }
      // Reschedule the *same* entry for its next occurrence (tomorrow, usually).
      if (!stopped) scheduleOne(getScheduleById(s.id) ?? s);
    }, delayMs);
    timers.set(s.id, handle);
    logger.info(
      { id: s.id, name: s.name, next: next.toISOString() },
      "schedule armed"
    );
  }

  /**
   * Inhalen als we nu in het actieve venster zitten.
   * - Met catchUpOnEnable+activeUntil: dat venster.
   * - Bij force/boot zonder config: impliciet [trigger vandaag → volgende fire).
   * - boot: skip als lastRun al in dit venster (geen dubbele fire na reboot).
   * - force (logica-aan): altijd inhalen, ook na eerdere run dezelfde avond.
   */
  async function maybeCatchUp(
    s: Schedule,
    reason: "edge" | "force" | "boot"
  ): Promise<void> {
    const cfg = getConfig();
    const now = new Date();
    let win: { start: Date; end: Date } | null = null;

    if (s.catchUpOnEnable && s.activeUntil) {
      win = activeWindowAround(s, cfg, now);
      if (!win || now < win.start || now >= win.end) {
        logger.info(
          {
            id: s.id,
            reason,
            now: now.toISOString(),
            start: win?.start.toISOString(),
            end: win?.end.toISOString()
          },
          "schedule catch-up skipped: outside configured window"
        );
        return;
      }
    } else if (reason === "force" || reason === "boot") {
      const tz = cfg.project.timezone ?? "Europe/Amsterdam";
      const day0 = startOfLocalDay(now, tz);
      const start = fireTimeOnDay(s.trigger, day0, cfg);
      if (!start || now < start) {
        logger.info(
          { id: s.id, reason },
          "schedule catch-up skipped: before today's trigger"
        );
        return;
      }
      const next = nextFireTime(s.trigger, cfg, now);
      const end =
        next ?? new Date(day0.getTime() + 36 * 60 * 60 * 1000);
      win = { start, end };
      if (now >= end) {
        logger.info(
          { id: s.id, reason },
          "schedule catch-up skipped: past implicit window"
        );
        return;
      }
    } else {
      logger.info(
        { id: s.id, reason },
        "schedule catch-up skipped: not configured"
      );
      return;
    }

    if (reason === "boot" && s.lastRun) {
      const last = Date.parse(s.lastRun);
      if (Number.isFinite(last) && last >= win.start.getTime()) {
        logger.info(
          { id: s.id },
          "schedule catch-up skipped: already ran this window (boot)"
        );
        return;
      }
    }

    if (!scheduleConditionsMet(s, bus, cfg)) {
      logger.info(
        { id: s.id, name: s.name, reason },
        "schedule catch-up skipped: condition not met"
      );
      return;
    }
    logger.info(
      {
        id: s.id,
        name: s.name,
        reason,
        start: win.start.toISOString(),
        end: win.end.toISOString()
      },
      "schedule catch-up fire (enabled mid-window)"
    );
    await fire(s, bus, media);
    markRan(s.id);
  }

  function rescheduleAll(opts?: RescheduleOpts) {
    clearTimers();
    const cfg = getConfig();
    const force = new Set(opts?.forceCatchUpIds ?? []);
    const doBoot = !bootCatchUpDone;
    const catchUps: { s: Schedule; reason: "edge" | "force" | "boot" }[] =
      [];
    for (const s of cfg.schedules ?? []) {
      const prev = wasEnabled.get(s.id);
      const on = s.enabled === true;
      wasEnabled.set(s.id, on);
      if (on) {
        if (force.has(s.id)) {
          catchUps.push({ s, reason: "force" });
        } else if (prev === false) {
          catchUps.push({ s, reason: "edge" });
        } else if (doBoot && prev === undefined) {
          catchUps.push({ s, reason: "boot" });
        }
      }
      scheduleOne(s);
    }
    bootCatchUpDone = true;
    for (const { s, reason } of catchUps) {
      void maybeCatchUp(s, reason).catch((err) =>
        logger.warn({ err, id: s.id }, "schedule catch-up failed")
      );
    }
  }

  rescheduleAll();

  const handle: SchedulerHandle = {
    reschedule: (opts) => rescheduleAll(opts),
    async runNow(id) {
      const s = getScheduleById(id);
      if (!s) throw new Error("unknown schedule");
      await fire(s, bus, media);
      markRan(id);
    },
    stop() {
      stopped = true;
      clearTimers();
      if (activeScheduler === handle) activeScheduler = null;
    }
  };
  activeScheduler = handle;
  return handle;
}

/* ---------------------------- fire helpers ---------------------------- */

async function fire(s: Schedule, bus: KnxBus, media: MediaManager) {
  logger.info({ id: s.id, name: s.name, trigger: s.trigger.kind }, "schedule fire");
  await executeAction(s.action, bus, media);
}

async function executeAction(
  action: ScheduleAction,
  bus: KnxBus,
  media: MediaManager
) {
  if (action.kind === "scene") {
    const cfg = getConfig();
    const steps =
      action.steps && action.steps.length > 0
        ? action.steps
        : [{ sceneId: action.sceneId }];
    for (const step of steps) {
      if (step.delayMs && step.delayMs > 0) {
        await new Promise<void>((r) => setTimeout(r, step.delayMs));
      }
      const hit = findScene(cfg, step.sceneId);
      if (!hit) {
        logger.warn(
          { sceneId: step.sceneId },
          "schedule: scene no longer exists"
        );
        continue;
      }
      await runScene(hit.scene, bus, cfg, media);
    }
    return;
  }
  await runActionList(action.actions, bus, media);
}

async function runActionList(
  actions: SceneAction[],
  bus: KnxBus,
  media: MediaManager
) {
  const synth = { id: "__schedule_adhoc__", name: "schedule", actions };
  await runScene(synth, bus, getConfig(), media);
}

function getScheduleById(id: string): Schedule | undefined {
  return (getConfig().schedules ?? []).find((x) => x.id === id);
}

function markRan(id: string) {
  try {
    updateConfig((draft) => {
      const s = (draft.schedules ?? []).find((x) => x.id === id);
      if (s) s.lastRun = new Date().toISOString();
    });
  } catch (err) {
    logger.warn({ err, id }, "could not persist lastRun");
  }
}

/* ------------------------------ math ---------------------------------- */

/**
 * Compute the next fire time for a trigger, starting from `from`.
 * Walks forward up to 14 days before giving up – handles "only Sunday
 * sunset" cases and gracefully skips days that fall outside the
 * notBefore/notAfter guards.
 */
export function nextFireTime(
  trigger: ScheduleTrigger,
  cfg: HouseConfig,
  from: Date
): Date | null {
  const tz = cfg.project.timezone ?? "Europe/Amsterdam";

  for (let dayShift = 0; dayShift < 14; dayShift++) {
    const candidateDay = addDays(startOfLocalDay(from, tz), dayShift);
    const t = fireTimeOnDay(trigger, candidateDay, cfg);
    if (t && t > from) return t;
  }
  return null;
}

/** Trigger instant on a local calendar day, or null if that day is skipped. */
export function fireTimeOnDay(
  trigger: ScheduleTrigger,
  candidateDay: Date,
  cfg: HouseConfig
): Date | null {
  const tz = cfg.project.timezone ?? "Europe/Amsterdam";
  const loc = cfg.project.location;
  if (!allowedOnWeekday(trigger.days, candidateDay, tz)) return null;

  if (trigger.kind === "time") {
    return atLocalTime(candidateDay, trigger.time, tz);
  }
  if (!loc) {
    logger.warn("schedule: astro trigger requires project.location");
    return null;
  }
  const base = sunEvent(candidateDay, trigger.event, loc);
  if (!base) return null;
  let t = new Date(base.getTime() + (trigger.offsetMin ?? 0) * 60_000);
  const lower = trigger.notBefore
    ? resolveGuard(trigger.notBefore, candidateDay, cfg)
    : null;
  const upper = trigger.notAfter
    ? resolveGuard(trigger.notAfter, candidateDay, cfg)
    : null;
  if (lower && t < lower) t = lower;
  if (upper && t > upper) return null;
  return t;
}

/**
 * Active window for catch-up: [trigger today|yesterday, activeUntil).
 * If until ≤ start on the same day, until is resolved on the next day
 * (sunset → next sunrise / late clock time).
 */
export function activeWindowAround(
  s: Schedule,
  cfg: HouseConfig,
  at: Date
): { start: Date; end: Date } | null {
  if (!s.activeUntil) return null;
  const tz = cfg.project.timezone ?? "Europe/Amsterdam";
  const day0 = startOfLocalDay(at, tz);
  const dayPrev = addDays(day0, -1);

  const tryDay = (day: Date): { start: Date; end: Date } | null => {
    const start = fireTimeOnDay(s.trigger, day, cfg);
    if (!start) return null;
    let end = resolveGuard(s.activeUntil!, day, cfg);
    if (!end) return null;
    if (end.getTime() <= start.getTime()) {
      end = resolveGuard(s.activeUntil!, addDays(day, 1), cfg);
      if (!end) return null;
    }
    return { start, end };
  };

  const today = tryDay(day0);
  if (today && at >= today.start && at < today.end) return today;
  const prev = tryDay(dayPrev);
  if (prev && at >= prev.start && at < prev.end) return prev;
  return today;
}

function resolveGuard(
  g: ScheduleGuard,
  day: Date,
  cfg: HouseConfig
): Date | null {
  const tz = cfg.project.timezone ?? "Europe/Amsterdam";
  if (g.kind === "time") return atLocalTime(day, g.time, tz);
  if (!cfg.project.location) return null;
  const ev = sunEvent(day, g.event, cfg.project.location);
  if (!ev) return null;
  return new Date(ev.getTime() + (g.offsetMin ?? 0) * 60_000);
}

function sunEvent(
  day: Date,
  event: "sunrise" | "sunset",
  loc: { lat: number; lon: number }
): Date | null {
  // `day` is local midnight and may still be the previous UTC date.
  // SunCalc v2 uses the UTC solar day of the input, so probe at local noon.
  const probe = new Date(day.getTime() + 12 * 60 * 60 * 1000);
  const times = SunCalc.getTimes(probe, loc.lat, loc.lon);
  const out = event === "sunrise" ? times.sunrise : times.sunset;
  if (!out) return null;
  if (out instanceof Date && Number.isNaN(out.getTime())) return null;
  return out;
}

/**
 * True between (sunset + offset) and (next sunrise + offset).
 * Fail-closed when project.location is missing or sun times unknown.
 */
export function isAstroDark(
  cfg: HouseConfig,
  at: Date = new Date(),
  offsetMin = 0
): boolean {
  const loc = cfg.project.location;
  if (!loc) return false;
  const tz = cfg.project.timezone ?? "Europe/Amsterdam";
  const day0 = startOfLocalDay(at, tz);
  const dayPrev = addDays(day0, -1);
  const dayNext = addDays(day0, 1);
  const offMs = offsetMin * 60_000;

  const sunsetToday = sunEvent(day0, "sunset", loc);
  const sunriseToday = sunEvent(day0, "sunrise", loc);
  const sunsetPrev = sunEvent(dayPrev, "sunset", loc);
  const sunriseNext = sunEvent(dayNext, "sunrise", loc);
  if (!sunsetToday || !sunriseToday || !sunsetPrev || !sunriseNext) return false;

  const darkStartToday = new Date(sunsetToday.getTime() + offMs);
  const lightStartToday = new Date(sunriseToday.getTime() + offMs);
  const darkStartPrev = new Date(sunsetPrev.getTime() + offMs);
  const lightStartNext = new Date(sunriseNext.getTime() + offMs);

  // After today's sunset → dark until tomorrow's sunrise.
  if (at >= darkStartToday) return at < lightStartNext;
  // Before today's sunrise → still dark from yesterday's sunset.
  if (at < lightStartToday) return at >= darkStartPrev;
  // Daytime.
  return false;
}

/* ------------------------- time zone plumbing ------------------------- */
// We deliberately avoid adding Luxon/date-fns-tz — for the couple of
// operations we need, `Intl.DateTimeFormat` is precise enough and keeps
// the dependency surface small.

function allowedOnWeekday(
  mask: import("./types").WeekdayMask,
  day: Date,
  tz: string
): boolean {
  const parts = localParts(day, tz);
  // parts.weekday is 0=Sun..6=Sat in Intl output — normalize to Mon=0..Sun=6.
  const isoIdx = (parts.weekday + 6) % 7;
  return !!mask[isoIdx];
}

/** Return the UTC Date corresponding to local midnight on the given day. */
function startOfLocalDay(base: Date, tz: string): Date {
  const { year, month, day } = localParts(base, tz);
  // Find a UTC offset such that formatting(`y-m-d 00:00`) in `tz` lines up.
  // Binary search is overkill — one Intl round-trip is enough because tz
  // offsets are always in whole minutes and we only care about "same day".
  return fromLocal(year, month, day, 0, 0, tz);
}

function atLocalTime(day: Date, hhmm: string, tz: string): Date {
  const [h, m] = hhmm.split(":").map((x) => Number(x));
  if (!Number.isFinite(h) || !Number.isFinite(m)) return day;
  const parts = localParts(day, tz);
  return fromLocal(parts.year, parts.month, parts.day, h, m, tz);
}

function addDays(d: Date, n: number): Date {
  const out = new Date(d);
  out.setUTCDate(out.getUTCDate() + n);
  return out;
}

/** Break a Date into local components in the given IANA time zone. */
function localParts(d: Date, tz: string): {
  year: number;
  month: number; // 1..12
  day: number;   // 1..31
  hour: number;
  minute: number;
  weekday: number; // 0 = Sun..6 = Sat
} {
  const f = new Intl.DateTimeFormat("en-US", {
    timeZone: tz,
    hour12: false,
    weekday: "short",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit"
  });
  const parts = f.formatToParts(d);
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? "";
  const weekdayMap: Record<string, number> = {
    Sun: 0, Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6
  };
  return {
    year: Number(get("year")),
    month: Number(get("month")),
    day: Number(get("day")),
    hour: Number(get("hour")) % 24, // Intl returns "24" at midnight on some locales
    minute: Number(get("minute")),
    weekday: weekdayMap[get("weekday")] ?? 0
  };
}

/** Find the UTC instant whose local time in `tz` is the given y/m/d h:m.
 *  We iterate once: compute the UTC candidate assuming UTC, measure the
 *  offset in tz, then correct. Good enough for non-ambiguous wall times
 *  (ambiguity around DST "fall back" resolves to the earlier instant). */
function fromLocal(
  year: number,
  month: number,
  day: number,
  hour: number,
  minute: number,
  tz: string
): Date {
  // First guess: treat the given numbers as UTC.
  const guess = new Date(Date.UTC(year, month - 1, day, hour, minute));
  // Measure the offset we actually got after rendering in tz.
  const lp = localParts(guess, tz);
  // Difference between desired local and observed local, in minutes.
  const desiredMin =
    (year * 12 * 31 + month * 31 + day) * 24 * 60 + hour * 60 + minute;
  const observedMin =
    (lp.year * 12 * 31 + lp.month * 31 + lp.day) * 24 * 60 +
    lp.hour * 60 +
    lp.minute;
  const diffMin = desiredMin - observedMin;
  return new Date(guess.getTime() + diffMin * 60_000);
}
