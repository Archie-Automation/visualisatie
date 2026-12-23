import type {
  HouseConfig,
  LogicCondition,
  LogicRule,
  LogicStep,
  LogicTrigger
} from "./types";

/** Dutch auto-summary for installer list cards and persistence. */
export function describeLogic(rule: LogicRule, cfg: HouseConfig): string {
  const starts =
    rule.triggers && rule.triggers.length > 0
      ? rule.triggers
      : [rule.trigger];
  const when =
    starts.length === 1
      ? describeTrigger(starts[0]!, cfg)
      : starts.map((t) => describeTrigger(t, cfg)).join(", of ");
  const onlyIf =
    rule.conditionsEnabled === true
      ? (rule.conditions ?? [])
          .map((c) => describeCondition(c, cfg))
          .filter(Boolean)
      : [];
  const then = describeSteps(rule.steps, cfg);
  if (onlyIf.length) {
    return `${when}, alleen als ${onlyIf.join(" en ")}, ${then}`;
  }
  return `${when}, ${then}`;
}

function describeTrigger(t: LogicTrigger, cfg: HouseConfig): string {
  switch (t.kind) {
    case "knx": {
      const v =
        t.value === undefined
          ? "verandert"
          : t.value === true || t.value === 1 || t.value === "1"
            ? "aan gaat"
            : t.value === false || t.value === 0 || t.value === "0"
              ? "uit gaat"
              : `naar ${t.value} gaat`;
      return `Als groepsadres ${t.ga} ${v}`;
    }
    case "alarm": {
      const src =
        t.source === "knxAlarm"
          ? "KNX-alarm"
          : t.source === "satel"
            ? "Satel"
            : "het alarm";
      const part =
        t.partition != null
          ? ` partitie ${partitionName(cfg, t.partition)}`
          : "";
      const st =
        t.state === "disarmed"
          ? "uit gaat"
          : t.state === "alarm"
            ? "in alarm gaat"
            : t.state === "exit"
              ? "uitloop begint"
              : t.state === "entry"
                ? "inloop begint"
                : "aan gaat";
      return `Als ${src}${part} ${st}`;
    }
    case "intercom": {
      const name = intercomName(cfg, t.intercomId);
      return `Als deurbel ${name} overgaat`;
    }
    case "media": {
      const name = mediaName(cfg, t.deviceId);
      const act = mediaActionNl(t.action);
      return t.deviceId
        ? `Als ${name} een ${act}-commando krijgt`
        : `Als een mediaspeler een ${act}-commando krijgt`;
    }
    case "heos": {
      const name = mediaName(cfg, t.deviceId);
      return `Als ${name} ${t.activity} start`;
    }
    case "time":
      return `Elke ${daysNl(t.days)} om ${t.time}`;
    case "astro": {
      const ev = t.event === "sunrise" ? "zonsopgang" : "zonsondergang";
      const off = t.offsetMin ?? 0;
      const offTxt =
        off === 0
          ? ""
          : off > 0
            ? ` (${off} min erna)`
            : ` (${Math.abs(off)} min ervoor)`;
      return `Elke ${daysNl(t.days)} bij ${ev}${offTxt}`;
    }
  }
}

function describeCondition(c: LogicCondition, cfg: HouseConfig): string {
  switch (c.kind) {
    case "alarm": {
      const src =
        c.source === "knxAlarm"
          ? "KNX-alarm"
          : c.source === "satel"
            ? "Satel"
            : "het alarm";
      const part =
        c.partition != null
          ? ` partitie ${partitionName(cfg, c.partition)}`
          : "";
      if (c.state === "disarmed") return `${src}${part} uit is`;
      if (c.state === "alarm") return `${src}${part} in alarm is`;
      if (c.state === "exit") return `${src}${part} in uitloop is`;
      if (c.state === "entry") return `${src}${part} in inloop is`;
      const modeBits: string[] = [];
      if (c.armMode != null) modeBits.push(satelArmModeNl(c.armMode));
      if (c.knxMode != null) modeBits.push(`KNX ${c.knxMode}`);
      const mode =
        modeBits.length > 0 ? ` (${modeBits.join(", ")})` : "";
      return `${src}${part} aan is${mode}`;
    }
    case "timeWindow":
      return `het tussen ${c.from} en ${c.to} is`;
    case "knxStatus":
      return `GA ${c.ga} gelijk is aan ${c.equals}`;
    case "astro": {
      const off = c.offsetMin ?? 0;
      const offTxt =
        off === 0
          ? ""
          : off > 0
            ? ` (${off} min later)`
            : ` (${Math.abs(off)} min eerder)`;
      return c.phase === "dark"
        ? `het donker is${offTxt}`
        : `het licht is${offTxt}`;
    }
  }
}

function describeSteps(steps: LogicStep[], cfg: HouseConfig): string {
  if (!steps.length) return "doe niets";
  const parts: string[] = [];
  for (const s of steps) {
    if (s.kind === "wait") {
      parts.push(`wacht ${formatSec(s.delayMs)}`);
      continue;
    }
    const delay =
      s.delayMs && s.delayMs > 0 ? `na ${formatSec(s.delayMs)} ` : "";
    if (s.kind === "scene") {
      parts.push(`${delay}start scène ${sceneName(cfg, s.sceneId)}`);
    } else if (s.kind === "knx") {
      parts.push(`${delay}schrijf ${s.ga} (${s.role}=${stringifyVal(s.value)})`);
    } else if (s.kind === "device") {
      parts.push(`${delay}${describeDeviceStep(s, cfg)}`);
    } else if (s.kind === "media") {
      parts.push(`${delay}${describeMediaStep(s, cfg)}`);
    } else if (s.kind === "schedule") {
      const nm = scheduleName(cfg, s.scheduleId);
      parts.push(
        `${delay}${s.enabled ? "zet tijdschema aan" : "zet tijdschema uit"} (${nm})`
      );
    }
  }
  if (parts.length === 1) return parts[0]!;
  if (parts.length === 2) return `${parts[0]} en ${parts[1]}`;
  return `${parts.slice(0, -1).join(", ")} en ${parts[parts.length - 1]}`;
}

function describeDeviceStep(
  s: Extract<LogicStep, { kind: "device" }>,
  cfg: HouseConfig
): string {
  const name = deviceName(cfg, s.deviceId);
  const actions = Array.isArray(s.actions) ? s.actions : [];
  const dim = actions.find(
    (a) => a.role === "dim_value" && typeof a.value === "number"
  );
  if (dim && typeof dim.value === "number") {
    return `zet ${name} op ${dim.value}%`;
  }
  const pos = actions.find(
    (a) => a.role === "position" && typeof a.value === "number"
  );
  if (pos && typeof pos.value === "number") {
    return `zet ${name} op ${pos.value}%`;
  }
  const sw = actions.find((a) => a.role === "switch");
  if (sw) {
    const on = sw.value === true || sw.value === 1;
    return on ? `zet ${name} aan` : `zet ${name} uit`;
  }
  return `zet ${name}`;
}

function deviceName(cfg: HouseConfig, id: string | undefined): string {
  if (!id) return "apparaat";
  for (const d of cfg.devices ?? []) {
    if (d.id === id) return d.name;
  }
  for (const f of cfg.floors) {
    for (const r of f.rooms) {
      for (const d of r.devices) {
        if (d.id === id) return d.name;
      }
    }
  }
  return id;
}

function describeMediaStep(
  s: Extract<LogicStep, { kind: "media" }>,
  cfg: HouseConfig
): string {
  const name = mediaName(cfg, s.deviceId);
  switch (s.mediaKind) {
    case "transport":
      return `${mediaActionNl(s.action)} ${name}`;
    case "volume":
      return `zet volume van ${name} op ${s.value}`;
    case "mute":
      return s.muted ? `demp ${name}` : `zet demping van ${name} uit`;
    case "preset":
      return `speel preset ${s.presetName ?? s.presetId} op ${name}`;
    case "ungroup":
      return `ontkoppel ${name}`;
  }
}

function mediaActionNl(a: string): string {
  switch (a) {
    case "play":
      return "play";
    case "pause":
      return "pauze";
    case "stop":
      return "stop";
    case "next":
      return "volgende";
    case "previous":
      return "vorige";
    case "mute":
      return "mute";
    case "volume":
      return "volume";
    case "preset":
      return "preset";
    default:
      return a;
  }
}

function formatSec(ms: number): string {
  if (ms < 1000) return `${ms} ms`;
  const s = ms / 1000;
  return Number.isInteger(s) ? `${s} seconden` : `${s.toFixed(1)} seconden`;
}

function stringifyVal(v: unknown): string {
  if (typeof v === "boolean") return v ? "aan" : "uit";
  if (Array.isArray(v)) return v.join(",");
  return String(v);
}

function daysNl(days: boolean[]): string {
  if (!Array.isArray(days) || days.length < 7) return "dag";
  const all = days.every(Boolean);
  if (all) return "dag";
  const names = ["ma", "di", "wo", "do", "vr", "za", "zo"];
  const on = days
    .map((d, i) => (d ? names[i] : null))
    .filter((x): x is string => !!x);
  if (on.length === 5 && days[0] && days[1] && days[2] && days[3] && days[4]) {
    return "werkdag";
  }
  if (on.length === 2 && days[5] && days[6]) return "weekend";
  return on.join("/");
}

function scheduleName(cfg: HouseConfig, id: string): string {
  const hit = (cfg.schedules ?? []).find((s) => s.id === id);
  return hit?.name ?? id;
}

function sceneName(cfg: HouseConfig, id: string): string {
  for (const s of cfg.scenes ?? []) {
    if (s.id === id) return s.name;
  }
  for (const f of cfg.floors) {
    for (const r of f.rooms) {
      for (const s of r.scenes ?? []) {
        if (s.id === id) return s.name;
      }
    }
  }
  return id;
}

function mediaName(cfg: HouseConfig, id: string | undefined): string {
  if (!id) return "mediaspeler";
  for (const d of cfg.devices ?? []) {
    if (d.id === id) return d.name;
  }
  for (const f of cfg.floors) {
    for (const r of f.rooms) {
      for (const d of r.devices) {
        if (d.id === id) return d.name;
      }
    }
  }
  return id;
}

function intercomName(cfg: HouseConfig, id: string | undefined): string {
  if (!id) return "intercom";
  const hit = (cfg.intercoms ?? []).find((i) => i.id === id);
  return hit?.name ?? id;
}

function partitionName(cfg: HouseConfig, n: number): string {
  const p = (cfg.satel?.partitions ?? []).find((x) => x.number === n);
  return p?.name ? `${p.name} (${n})` : String(n);
}

function satelArmModeNl(mode: number): string {
  switch (mode) {
    case 0:
      return "volledig inschakelen";
    case 1:
      return "gedeeltelijk inschakelen";
    case 2:
      return "nachtmodus";
    case 3:
      return "inschakelen zonder vertraging";
    default:
      return `modus ${mode}`;
  }
}
