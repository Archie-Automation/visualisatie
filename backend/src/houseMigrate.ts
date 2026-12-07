/**
 * Canonicalize house.json after load / before persist.
 * Idempotent: safe to run on every boot and every save.
 *
 * Goal: code updates must not depend on stale derived fields (e.g. old
 * Dutch `description` text) or ambiguous omitted defaults.
 */
import { describeLogic } from "./logicDescribe";
import { logger } from "./logger";
import type { HouseConfig, LogicRule, LogicStep } from "./types";

/** Bump when a one-shot structural migration is added below. */
export const HOUSE_FORMAT_VERSION = 1;

/**
 * Normalize logics / derived fields. Returns true if anything changed.
 */
export function migrateHouse(cfg: HouseConfig): boolean {
  let changed = false;
  const from = cfg.houseFormatVersion ?? 0;

  if (from < 1) {
    if (normalizeLogicsV1(cfg)) changed = true;
    cfg.houseFormatVersion = HOUSE_FORMAT_VERSION;
    changed = true;
  }

  // Always: generated copy tracks current code (fixes “ingesloten” e.d.).
  if (rebuildLogicDescriptions(cfg)) changed = true;
  if (coerceLogicScheduleSteps(cfg)) changed = true;

  if (cfg.houseFormatVersion !== HOUSE_FORMAT_VERSION) {
    cfg.houseFormatVersion = HOUSE_FORMAT_VERSION;
    changed = true;
  }

  if (changed) {
    logger.info(
      { from, to: cfg.houseFormatVersion },
      "house.json migrated/normalized"
    );
  }
  return changed;
}

/** Explicit defaults for house logics (format v1). */
function normalizeLogicsV1(cfg: HouseConfig): boolean {
  const logics = cfg.logics;
  if (!logics?.length) return false;
  let changed = false;
  for (const rule of logics) {
    if (syncPrimaryTrigger(rule)) changed = true;
    const conds = rule.conditions ?? [];
    if (rule.conditionsEnabled === undefined) {
      // Had conditions → keep evaluating; else off (matches installer default).
      rule.conditionsEnabled = conds.length > 0;
      changed = true;
    }
    if (!Array.isArray(rule.conditions)) {
      rule.conditions = [];
      changed = true;
    }
  }
  return changed;
}

function syncPrimaryTrigger(rule: LogicRule): boolean {
  if (rule.triggers && rule.triggers.length > 0) {
    const first = rule.triggers[0]!;
    if (JSON.stringify(rule.trigger) !== JSON.stringify(first)) {
      rule.trigger = first;
      return true;
    }
  }
  return false;
}

function rebuildLogicDescriptions(cfg: HouseConfig): boolean {
  const logics = cfg.logics;
  if (!logics?.length) return false;
  let changed = false;
  for (const rule of logics) {
    const next = describeLogic(rule, cfg);
    if (rule.description !== next) {
      rule.description = next;
      changed = true;
    }
  }
  return changed;
}

function coerceLogicScheduleSteps(cfg: HouseConfig): boolean {
  const logics = cfg.logics;
  if (!logics?.length) return false;
  let changed = false;
  for (const rule of logics) {
    for (const step of rule.steps) {
      if (!isScheduleStep(step)) continue;
      const coerced = step.enabled === true;
      if (step.enabled !== coerced) {
        step.enabled = coerced;
        changed = true;
      }
      if (typeof step.scheduleId === "string") {
        const id = step.scheduleId.trim();
        if (id !== step.scheduleId) {
          step.scheduleId = id;
          changed = true;
        }
      }
    }
  }
  return changed;
}

function isScheduleStep(
  step: LogicStep
): step is Extract<LogicStep, { kind: "schedule" }> {
  return step.kind === "schedule";
}
