/**
 * House-wide soft automation. Best-effort on the NUC — never throws into
 * the KNX/alarm/media hot path.
 */
import { findScene, getConfig, getConfigVersion, updateConfig } from "./config";
import {
  alarmConditionMet,
  alarmEdge,
  alarmStartupChange,
  getAlarmSnapshot,
  onAlarmLogicChange,
  startAlarmLogicStatus
} from "./alarmLogicStatus";
import { logger } from "./logger";
import {
  isAstroDark,
  nextFireTime,
  scheduleReschedule
} from "./scheduler";
import { runScene } from "./scenes";
import type { KnxBus } from "./knxBus";
import type { MediaManager } from "./media/manager";
import type {
  HouseConfig,
  LogicCondition,
  LogicRule,
  LogicStep,
  LogicTrigger,
  Scene,
  SceneAction,
  SceneMediaAction,
  ScheduleTrigger
} from "./types";

let active: LogicRuntimeHandle | null = null;
/** Optional: push config_changed after logic mutates schedules (UI refresh). */
let configChangedNotify: ((version: number) => void) | null = null;

export function setLogicConfigChangedNotify(
  fn: ((version: number) => void) | null
): void {
  configChangedNotify = fn;
}

export function logicNotifyIntercomRing(intercomId: string): void {
  active?.onIntercomRing(intercomId);
}

export function logicNotifyMediaCommand(
  deviceId: string,
  action: "play" | "pause" | "stop" | "next" | "previous" | "mute" | "volume" | "preset"
): void {
  active?.onMediaCommand(deviceId, action);
}

export function logicNotifyHeosActivity(deviceId: string, activity: string): void {
  active?.onHeosActivity(deviceId, activity);
}

export function logicReschedule(): void {
  active?.reschedule();
}

export type LogicRuntimeHandle = {
  reschedule(): void;
  /** Intercom ring hook. */
  onIntercomRing(intercomId: string): void;
  /** After a successful media command. */
  onMediaCommand(
    deviceId: string,
    action: "play" | "pause" | "stop" | "next" | "previous" | "mute" | "volume" | "preset"
  ): void;
  /** HEOS activity became active, from the app or from the receiver. */
  onHeosActivity(deviceId: string, activity: string): void;
  stop(): void;
};

const DEFAULT_COOLDOWN_SEC = 2;

/** Prefer `triggers` (OR); fall back to legacy single `trigger`. */
export function ruleTriggers(rule: LogicRule): LogicTrigger[] {
  if (rule.triggers && rule.triggers.length > 0) return rule.triggers;
  return [rule.trigger];
}

/** Missing field keeps the old behaviour: the start snapshot may fire the rule. */
export function logicRunsOnRestart(rule: Pick<LogicRule, "runOnRestart">): boolean {
  return rule.runOnRestart !== false;
}

export function startLogicRuntime(
  bus: KnxBus,
  media: MediaManager
): LogicRuntimeHandle {
  startAlarmLogicStatus();

  const lastFire = new Map<string, number>();
  const running = new Set<string>();
  /** Timer key = `${ruleId}#${triggerIndex}` for time/astro arms. */
  const timers = new Map<string, NodeJS.Timeout>();
  let stopped = false;
  let seenVersion = getConfigVersion();
  /** GAs already in cache, or already seen once, are past the boot snapshot. */
  const knxSeen = new Set(bus.getAll().map((st) => st.ga));
  const alarmPrimed = {
    satel: getAlarmSnapshot().satelPartitions.size > 0,
    knx: getAlarmSnapshot().knxAlarm !== "unknown"
  };

  const onBus = (state: { ga: string; value: unknown }) => {
    tryRefresh();
    const bootRead = !knxSeen.has(state.ga);
    knxSeen.add(state.ga);
    for (const rule of enabledRules()) {
      for (const tr of ruleTriggers(rule)) {
        if (tr.kind !== "knx") continue;
        if (tr.ga !== state.ga) continue;
        if (!knxTriggerMatches(tr, state.value)) continue;
        if (bootRead && !logicRunsOnRestart(rule)) {
          logger.info(
            { id: rule.id, ga: state.ga },
            "logic skipped: server start"
          );
          break;
        }
        void tryFire(rule, "knx");
        break;
      }
    }
  };
  bus.on("stateChanged", onBus);

  const unsubAlarm = onAlarmLogicChange((prev, next) => {
    tryRefresh();
    const startup = alarmStartupChange(prev, next, alarmPrimed);
    if (next.satelPartitions.size > 0) alarmPrimed.satel = true;
    if (next.knxAlarm !== "unknown") alarmPrimed.knx = true;
    for (const rule of enabledRules()) {
      for (const tr of ruleTriggers(rule)) {
        if (tr.kind !== "alarm") continue;
        if (!alarmEdge(tr, prev, next)) continue;
        if (startup && !logicRunsOnRestart(rule)) {
          logger.info(
            { id: rule.id, want: tr.state },
            "logic skipped: server start"
          );
          break;
        }
        logger.info(
          {
            id: rule.id,
            want: tr.state,
            source: tr.source ?? "any",
            overall: { from: prev.state, to: next.state },
            knx: { from: prev.knxAlarm, to: next.knxAlarm },
            satelSize: next.satelPartitions.size
          },
          "logic alarm edge"
        );
        void tryFire(rule, "alarm");
        break;
      }
    }
  });

  function tryRefresh(): void {
    const v = getConfigVersion();
    if (v === seenVersion) return;
    seenVersion = v;
    armTimeTriggers();
  }

  function enabledRules(): LogicRule[] {
    return (getConfig().logics ?? []).filter((r) => r.enabled !== false);
  }

  function armTimeTriggers(): void {
    for (const t of timers.values()) clearTimeout(t);
    timers.clear();
    if (stopped) return;
    const cfg = getConfig();
    for (const rule of enabledRules()) {
      const list = ruleTriggers(rule);
      for (let i = 0; i < list.length; i++) {
        const tr = list[i]!;
        if (tr.kind !== "time" && tr.kind !== "astro") continue;
        armOneSlot(rule, i, tr, cfg);
      }
    }
  }

  function armOneSlot(
    rule: LogicRule,
    index: number,
    tr: Extract<LogicTrigger, { kind: "time" | "astro" }>,
    cfg: HouseConfig
  ): void {
    const key = `${rule.id}#${index}`;
    const next = nextFireTime(toScheduleTrigger(tr), cfg, new Date());
    if (!next) return;
    const delayMs = next.getTime() - Date.now();
    if (delayMs <= 0) return;
    const handle = setTimeout(() => {
      timers.delete(key);
      void tryFire(rule, "time").finally(() => {
        if (stopped) return;
        const live = enabledRules().find((r) => r.id === rule.id);
        if (!live) return;
        const liveTr = ruleTriggers(live)[index];
        if (!liveTr || (liveTr.kind !== "time" && liveTr.kind !== "astro")) {
          return;
        }
        armOneSlot(live, index, liveTr, getConfig());
      });
    }, delayMs);
    timers.set(key, handle);
  }

  async function tryFire(rule: LogicRule, reason: string): Promise<void> {
    if (stopped) return;
    const live =
      (getConfig().logics ?? []).find((r) => r.id === rule.id) ?? rule;
    if (live.enabled === false) return;
    if (running.has(live.id)) return;
    const cool = (live.cooldownSec ?? DEFAULT_COOLDOWN_SEC) * 1000;
    const last = lastFire.get(live.id) ?? 0;
    if (Date.now() - last < cool) return;
    // Alleen-als: expliciet aan, of legacy (veld ontbreekt) mét voorwaarden.
    const conds = live.conditions ?? [];
    const useConds =
      live.conditionsEnabled === true ||
      (live.conditionsEnabled !== false && conds.length > 0);
    if (useConds && !conditionsMet(conds, bus, getConfig())) {
      logger.info(
        { id: live.id, reason, conds: conds.length },
        "logic skipped: conditions not met"
      );
      return;
    }

    running.add(live.id);
    lastFire.set(live.id, Date.now());
    logger.info(
      { id: live.id, reason, steps: live.steps.length },
      "logic fire"
    );
    try {
      await runLogicSteps(live.steps, bus, media);
    } catch (err) {
      logger.warn({ err, id: live.id }, "logic run failed");
    } finally {
      running.delete(live.id);
    }
  }

  armTimeTriggers();

  const handle: LogicRuntimeHandle = {
    reschedule() {
      seenVersion = getConfigVersion();
      armTimeTriggers();
    },
    onIntercomRing(intercomId: string) {
      tryRefresh();
      for (const rule of enabledRules()) {
        for (const tr of ruleTriggers(rule)) {
          if (tr.kind !== "intercom") continue;
          if (tr.event !== "ring") continue;
          if (tr.intercomId && tr.intercomId !== intercomId) continue;
          void tryFire(rule, "intercom");
          break;
        }
      }
    },
    onMediaCommand(deviceId, action) {
      tryRefresh();
      for (const rule of enabledRules()) {
        for (const tr of ruleTriggers(rule)) {
          if (tr.kind !== "media") continue;
          if (tr.action !== action) continue;
          if (tr.deviceId && tr.deviceId !== deviceId) continue;
          void tryFire(rule, "media");
          break;
        }
      }
    },
    onHeosActivity(deviceId, activity) {
      tryRefresh();
      for (const rule of enabledRules()) {
        for (const tr of ruleTriggers(rule)) {
          if (tr.kind !== "heos") continue;
          if (tr.deviceId !== deviceId) continue;
          if (tr.activity !== activity) continue;
          void tryFire(rule, "heos");
          break;
        }
      }
    },
    stop() {
      stopped = true;
      bus.off("stateChanged", onBus);
      unsubAlarm();
      for (const t of timers.values()) clearTimeout(t);
      timers.clear();
      if (active === handle) active = null;
    }
  };
  active = handle;
  return handle;
}

function toScheduleTrigger(
  tr: Extract<LogicTrigger, { kind: "time" | "astro" }>
): ScheduleTrigger {
  if (tr.kind === "time") {
    return { kind: "time", time: tr.time, days: tr.days };
  }
  return {
    kind: "astro",
    event: tr.event,
    offsetMin: tr.offsetMin,
    days: tr.days
  };
}

function knxTriggerMatches(
  tr: Extract<LogicTrigger, { kind: "knx" }>,
  value: unknown
): boolean {
  const edge = tr.edge ?? "to";
  if (edge === "change" || tr.value === undefined) return true;
  return valuesEqual(value, tr.value);
}

function conditionsMet(
  conditions: LogicCondition[],
  bus: KnxBus,
  cfg: HouseConfig
): boolean {
  for (const c of conditions) {
    if (c.kind === "alarm") {
      if (
        !alarmConditionMet({
          source: c.source,
          partition: c.partition,
          state: c.state,
          armMode: c.armMode,
          knxMode: c.knxMode
        })
      ) {
        return false;
      }
      continue;
    }
    if (c.kind === "timeWindow") {
      if (!inTimeWindow(c.from, c.to, cfg.project.timezone ?? "Europe/Amsterdam")) {
        return false;
      }
      continue;
    }
    if (c.kind === "knxStatus") {
      const st = bus.getState(c.ga);
      if (!st || !valuesEqual(st.value, c.equals)) return false;
      continue;
    }
    if (c.kind === "astro") {
      const dark = isAstroDark(cfg, new Date(), c.offsetMin ?? 0);
      if (c.phase === "dark" ? !dark : dark) return false;
    }
  }
  return true;
}

function inTimeWindow(from: string, to: string, tz: string): boolean {
  const now = localHm(tz);
  const a = hmToMin(from);
  const b = hmToMin(to);
  if (a == null || b == null || now == null) return false;
  if (a === b) return true;
  if (a < b) return now >= a && now < b;
  // Wraps midnight.
  return now >= a || now < b;
}

function localHm(tz: string): number | null {
  try {
    const fmt = new Intl.DateTimeFormat("en-GB", {
      timeZone: tz,
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23"
    });
    const parts = fmt.formatToParts(new Date());
    const h = Number(parts.find((p) => p.type === "hour")?.value);
    const m = Number(parts.find((p) => p.type === "minute")?.value);
    if (!Number.isFinite(h) || !Number.isFinite(m)) return null;
    return h * 60 + m;
  } catch {
    return null;
  }
}

function hmToMin(hm: string): number | null {
  const m = /^(\d{2}):(\d{2})$/.exec(hm.trim());
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

function valuesEqual(a: unknown, b: unknown): boolean {
  if (a === b) return true;
  if (typeof a === "boolean" || typeof b === "boolean") {
    const aa = a === true || a === 1 || a === "1" || a === "true";
    const bb = b === true || b === 1 || b === "1" || b === "true";
    const aOff = a === false || a === 0 || a === "0" || a === "false";
    const bOff = b === false || b === 0 || b === "0" || b === "false";
    if ((aa || aOff) && (bb || bOff)) return aa === bb;
  }
  if (typeof a === "number" && typeof b === "number") return a === b;
  return String(a) === String(b);
}

export async function runLogicSteps(
  steps: LogicStep[],
  bus: KnxBus,
  media: MediaManager
): Promise<void> {
  const cfg = getConfig();
  for (const step of steps) {
    try {
      if (step.kind === "wait") {
        if (step.delayMs > 0) await delay(step.delayMs);
        continue;
      }
      if (step.delayMs && step.delayMs > 0) await delay(step.delayMs);
      if (step.kind === "scene") {
        const hit = findScene(cfg, step.sceneId);
        if (!hit) {
          logger.warn({ sceneId: step.sceneId }, "logic: scene missing");
          continue;
        }
        await runScene(hit.scene, bus, cfg, media);
        continue;
      }
      if (step.kind === "knx") {
        const { kind: _k, ...action } = step;
        const synth: Scene = {
          id: "__logic_knx__",
          name: "logic",
          actions: [action as SceneAction]
        };
        await runScene(synth, bus, cfg, media);
        continue;
      }
      if (step.kind === "device") {
        const actions = Array.isArray(step.actions) ? step.actions : [];
        if (!actions.length) {
          logger.warn(
            { deviceId: step.deviceId },
            "logic: device step has no actions"
          );
          continue;
        }
        const synth: Scene = {
          id: "__logic_device__",
          name: "logic",
          actions
        };
        await runScene(synth, bus, cfg, media);
        continue;
      }
      if (step.kind === "media" && step.mediaKind === "ungroup") {
        if (!media) {
          logger.warn({ deviceId: step.deviceId }, "logic: ungroup without media");
          continue;
        }
        await media.ungroup(step.deviceId);
        continue;
      }
      if (step.kind === "media") {
        const mediaAction = toSceneMediaAction(step);
        const synth: Scene = {
          id: "__logic_media__",
          name: "logic",
          actions: [],
          mediaActions: [mediaAction]
        };
        await runScene(synth, bus, cfg, media);
        continue;
      }
      if (step.kind === "schedule") {
        const scheduleId = String(step.scheduleId ?? "").trim();
        // Strict: alleen true zet aan; false/ontbrekend/andere waarde = uit.
        const enabled = step.enabled === true;
        let found = false;
        let prevEnabled: boolean | undefined;
        updateConfig((draft) => {
          const s = (draft.schedules ?? []).find((x) => x.id === scheduleId);
          if (!s) return;
          found = true;
          prevEnabled = s.enabled === true;
          s.enabled = enabled;
          if (!enabled) delete s.lastRun;
        });
        if (!found) {
          logger.warn(
            { scheduleId, stepEnabled: step.enabled },
            "logic: schedule missing"
          );
        } else {
          logger.info(
            {
              scheduleId,
              enabled,
              prevEnabled,
              stepEnabled: step.enabled
            },
            "logic: schedule enabled flag set"
          );
          scheduleReschedule(
            enabled ? { forceCatchUpIds: [scheduleId] } : undefined
          );
          configChangedNotify?.(getConfigVersion());
        }
      }
    } catch (err) {
      logger.warn({ err, step }, "logic step failed");
    }
  }
}

function toSceneMediaAction(
  step: Extract<LogicStep, { kind: "media" }>
): SceneMediaAction {
  switch (step.mediaKind) {
    case "transport":
      return {
        deviceId: step.deviceId,
        kind: "transport",
        action: step.action
      };
    case "volume":
      return {
        deviceId: step.deviceId,
        kind: "volume",
        value: step.value
      };
    case "mute":
      return {
        deviceId: step.deviceId,
        kind: "mute",
        muted: step.muted
      };
    case "preset":
      return {
        deviceId: step.deviceId,
        kind: "preset",
        presetId: step.presetId,
        presetName: step.presetName,
        uri: step.uri
      };
    case "ungroup":
      throw new Error("ungroup is handled before scene conversion");
  }
}

function delay(ms: number): Promise<void> {
  return new Promise((r) => setTimeout(r, ms));
}
