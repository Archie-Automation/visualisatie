import { logger } from "./logger";
import { dispatch } from "./commands";
import { getConfig, walkDevices } from "./config";
import {
  findClimateBySetpointGa,
  roundTenth,
  setpointControlOf,
  setpointLimits,
  setpointWriteRole
} from "./climateSetpoint";
import type { KnxBus } from "./knxBus";
import type { MediaManager } from "./media/manager";
import type { HouseConfig, Scene, SceneAction, SceneMediaAction } from "./types";
import { pulseKnxGa, syncFireplaceVirtualForDiscreteGa } from "./fireplacePulse";
import { encodeSceneByte } from "./knxScene";

/**
 * Execute a scene: fire every KNX and media action sequentially with any
 * per-action delay. Errors on individual steps are logged but do not abort
 * the rest of the scene.
 */
export async function runScene(
  scene: Scene,
  bus: KnxBus,
  cfg?: HouseConfig,
  media?: MediaManager
): Promise<void> {
  logger.info(
    {
      id: scene.id,
      name: scene.name,
      actions: scene.actions.length,
      mediaActions: scene.mediaActions?.length ?? 0,
      knx: scene.knx
    },
    "scene run"
  );
  if (scene.knx?.ga) {
    await bus.writeRaw(
      scene.knx.ga,
      Buffer.from([encodeSceneByte(scene.knx.number, false)]),
      8
    );
    return;
  }
  const house = cfg ?? getConfig();
  const actions = sceneActionsForBus(scene.actions, house);
  // De gateway ACK't het tunneltelegram ook als de actor het mist.
  // Een korte pauze houdt de burst binnen wat de lijn aankan.
  await writeSceneActions(actions, bus, house);
  await delay(SCENE_FEEDBACK_WAIT_MS);
  const missed = actions.filter((action) => sceneFeedbackMissed(action, bus, house));
  if (missed.length > 0) {
    logger.warn(
      { id: scene.id, missed: missed.map((a) => a.ga) },
      "scene feedback mismatch, retry"
    );
    await writeSceneActions(missed, bus, house);
    await delay(SCENE_FEEDBACK_WAIT_MS);
    const still = missed.filter((action) => sceneFeedbackMissed(action, bus, house));
    if (still.length > 0) {
      logger.warn(
        { id: scene.id, missed: still.map((a) => a.ga) },
        "scene feedback still mismatched"
      );
    }
  }
  for (const action of scene.mediaActions ?? []) {
    if (action.delayMs && action.delayMs > 0) {
      await delay(action.delayMs);
    }
    try {
      await writeSceneMediaAction(action, cfg, bus, media);
    } catch (err) {
      logger.warn({ err, action }, "scene media action failed");
    }
  }
}

const SCENE_WRITE_GAP_MS = 45;
const SCENE_FEEDBACK_WAIT_MS = 450;

async function writeSceneActions(
  actions: SceneAction[],
  bus: KnxBus,
  house: HouseConfig
): Promise<void> {
  for (const action of actions) {
    if (action.delayMs && action.delayMs > 0) {
      await delay(action.delayMs);
    }
    let sent = false;
    for (let attempt = 0; attempt < 2 && !sent; attempt++) {
      try {
        await writeSceneAction(action, bus, house);
        sent = true;
      } catch (err) {
        logger.warn({ err, action, attempt }, "scene action failed");
        if (attempt == 0) await delay(50);
      }
    }
    await delay(SCENE_WRITE_GAP_MS);
  }
}

/** Status-GA bij een scene-commando. Leeg als het apparaat geen terugmelding heeft. */
export function sceneFeedbackGa(
  cfg: HouseConfig,
  commandGa: string
): string | undefined {
  let hit: string | undefined;
  walkDevices(cfg, (device) => {
    const ga = (device as { ga?: Record<string, string | undefined> }).ga ?? {};
    const pairs: Array<[string | undefined, string | undefined]> = [
      [ga.switch, ga.switch_status],
      [ga.on, ga.on_status],
      [ga.dim_value, ga.dim_status],
      [ga.bright, ga.bright_status],
      [ga.cct, ga.cct_status],
      [ga.kelvin, ga.kelvin_status],
      [ga.kelvin_u16, ga.kelvin_u16_status]
    ];
    for (const [command, status] of pairs) {
      if (command === commandGa && status) hit = status;
    }
  });
  return hit;
}

export function sceneFeedbackMatches(want: unknown, got: unknown): boolean {
  if (typeof want === "boolean" || typeof got === "boolean") {
    const wantOn = want === true || want === 1 || want === "1";
    const gotOn = got === true || got === 1 || got === "1";
    const wantOff = want === false || want === 0 || want === "0";
    const gotOff = got === false || got === 0 || got === "0";
    if ((wantOn || wantOff) && (gotOn || gotOff)) return wantOn === gotOn;
  }
  if (typeof want === "number" && typeof got === "number") {
    // Dimactors ronden soms 1% af. Groter verschil is een gemist telegram.
    return Math.abs(want - got) <= 2;
  }
  return want === got;
}

function sceneFeedbackMissed(
  action: SceneAction,
  bus: KnxBus,
  cfg: HouseConfig
): boolean {
  const feedbackGa = sceneFeedbackGa(cfg, action.ga);
  if (!feedbackGa) return false;
  const state = bus.getState(feedbackGa);
  if (!state) return false;
  return !sceneFeedbackMatches(action.value, state.value);
}

/**
 * Dimmervalue is genoeg om een dimmer of TW-lamp te zetten. Oude scenes
 * sturen nog eerst het schakelbit; dat bit laten we weg als dezelfde scene
 * ook de helderheid schrijft.
 */
export function sceneActionsForBus(
  actions: SceneAction[],
  cfg: HouseConfig
): SceneAction[] {
  const levelGas = new Set<string>();
  const skipSwitch = new Set<string>();
  for (const a of actions) {
    if (
      a.role === "dim_value" ||
      a.role === "percent" ||
      a.role === "byte" ||
      a.role === "raw_bytes" ||
      a.role === "rgb232"
    ) {
      levelGas.add(a.ga);
    }
  }
  walkDevices(cfg, (d) => {
    const ga = (d as { ga?: Record<string, string | undefined> }).ga ?? {};
    const sw = ga.switch || ga.on;
    if (!sw) return;
    if (d.type === "light_dimmer") {
      if (ga.dim_value && levelGas.has(ga.dim_value)) skipSwitch.add(sw);
      return;
    }
    if (d.type !== "rgbw_ww") return;
    const levels = [
      ga.bright,
      ga.dim_value,
      ga.ww,
      ga.cw,
      ga.w,
      ga.r,
      ga.g,
      ga.b,
      ga.rgb232,
      ga.composite
    ];
    if (levels.some((g) => g && levelGas.has(g))) skipSwitch.add(sw);
  });
  if (skipSwitch.size === 0) return actions;
  return actions.filter(
    (a) =>
      !(
        skipSwitch.has(a.ga) &&
        (a.role === "switch" || a.role === "bit")
      )
  );
}

async function writeSceneMediaAction(
  a: SceneMediaAction,
  cfg: HouseConfig | undefined,
  bus: KnxBus,
  media: MediaManager | undefined
): Promise<void> {
  if (!cfg || !media) throw new Error("media manager unavailable");
  switch (a.kind) {
    case "transport":
      await dispatch(
        { kind: "media.transport", deviceId: a.deviceId, action: a.action },
        cfg,
        bus,
        media
      );
      return;
    case "volume":
      await dispatch(
        { kind: "media.volume", deviceId: a.deviceId, value: a.value },
        cfg,
        bus,
        media
      );
      return;
    case "mute":
      await dispatch(
        { kind: "media.mute", deviceId: a.deviceId, muted: a.muted },
        cfg,
        bus,
        media
      );
      return;
    case "preset":
      await dispatch(
        {
          kind: "media.preset",
          deviceId: a.deviceId,
          presetId: a.presetId,
          uri: a.uri
        },
        cfg,
        bus,
        media
      );
      return;
  }
}

async function writeSceneAction(
  a: SceneAction,
  bus: KnxBus,
  cfg: HouseConfig
): Promise<void> {
  if (a.role === "pulse") {
    await pulseKnxGa(bus, a.ga, a.pulseMs);
    syncFireplaceVirtualForDiscreteGa(a.ga);
    return;
  }
  if (a.role === "raw_bytes") {
    if (!Array.isArray(a.value)) throw new Error("raw_bytes action needs number[] value");
    const buf = Buffer.from(a.value.map((x) => clamp(Math.round(Number(x)), 0, 255)));
    await bus.writeRaw(a.ga, buf, buf.length * 8);
    return;
  }
  if (a.role === "rgb232") {
    const triplet = parseRgb232Value(a.value);
    await bus.write(a.ga, "rgb232", triplet);
    return;
  }
  const busRole = sceneBusRole(a, cfg);
  const value = coerceValue(a, cfg);
  await bus.write(a.ga, busRole, value);
}

/** Scene-acties blijven rol "setpoint"; het busformaat volgt de thermostaat. */
function sceneBusRole(a: SceneAction, cfg: HouseConfig): string {
  const base = sceneRoleToBusRole(a.role);
  if (a.role !== "setpoint") return base;
  const climate = findClimateBySetpointGa(cfg, a.ga);
  if (!climate) return base;
  return setpointWriteRole(setpointControlOf(climate));
}

function parseRgb232Value(
  v: SceneAction["value"]
): { red: number; green: number; blue: number } {
  if (Array.isArray(v) && v.length >= 3) {
    return {
      red: clamp(Math.round(Number(v[0])), 0, 255),
      green: clamp(Math.round(Number(v[1])), 0, 255),
      blue: clamp(Math.round(Number(v[2])), 0, 255)
    };
  }
  if (v != null && typeof v === "object" && !Array.isArray(v)) {
    const o = v as unknown as Record<string, unknown>;
    return {
      red: clamp(Math.round(Number(o.red)), 0, 255),
      green: clamp(Math.round(Number(o.green)), 0, 255),
      blue: clamp(Math.round(Number(o.blue)), 0, 255)
    };
  }
  throw new Error("rgb232 scene action needs [r,g,b] or {red,green,blue}");
}

function sceneRoleToBusRole(role: SceneAction["role"]): string {
  switch (role) {
    case "switch":
      return "switch";
    case "dim_value":
      return "dim_value";
    case "setpoint":
      return "setpoint";
    case "position":
      return "position";
    case "scene_number":
      return "scene_number";
    case "bit":
      return "bit";
    case "byte":
      return "byte";
    case "percent":
      return "percent";
    case "temperature":
      return "temperature";
    case "pulse":
    case "raw_bytes":
    case "rgb232":
      throw new Error("unreachable");
  }
}

function coerceValue(a: SceneAction, cfg: HouseConfig): number | boolean {
  const v = a.value;
  if (Array.isArray(v) || (typeof v === "object" && v !== null)) {
    throw new Error("coerceValue: expected scalar value");
  }
  if (a.role === "switch" || a.role === "bit") {
    if (typeof v === "boolean") return v;
    return v !== 0;
  }
  if (typeof v === "boolean") return v ? 1 : 0;
  if (a.role === "percent" || a.role === "dim_value" || a.role === "position") {
    return clamp(v, 0, 100);
  }
  if (a.role === "scene_number") {
    return clamp(Math.round(v), 0, 63);
  }
  if (a.role === "byte") {
    return clamp(Math.round(v), 0, 255);
  }
  if (a.role === "temperature") {
    // Climate setpoints are °C (≈5–35). Tunable-white Kelvin GAs reuse
    // the same DPT9 role with values like 2200–6500.
    if (typeof v === "number" && v > 100) return clamp(Math.round(v), 1000, 20000);
    return clamp(v, 5, 35);
  }
  if (a.role === "setpoint") {
    const climate = findClimateBySetpointGa(cfg, a.ga);
    if (climate && setpointControlOf(climate) !== "absolute") {
      const limits = setpointLimits(climate);
      return roundTenth(clamp(v, limits.min, limits.max));
    }
    return clamp(v, 5, 35);
  }
  return v;
}

function delay(ms: number): Promise<void> {
  return new Promise((r) => setTimeout(r, ms));
}

function clamp(n: number, min: number, max: number): number {
  return Math.max(min, Math.min(max, n));
}
