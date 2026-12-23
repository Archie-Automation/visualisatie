import type { HouseConfig } from "./types";

export type SatelArmModeStored = {
  mode: number;
  name: string;
  quiet_exit?: boolean;
};

export type SatelPartitionStored = {
  number: number;
  name: string;
  arm_modes?: SatelArmModeStored[];
  building_ids?: string[];
  visible?: boolean;
  follow_partition?: number;
};

const DEFAULT_ARM_MODE_NAMES: Record<number, string> = {
  0: "volledig inschakelen",
  1: "gedeeltelijk inschakelen",
  2: "nachtmodus",
  3: "inschakelen zonder vertraging"
};

const LEGACY_ARM_MODE_NAMES: Record<number, string> = {
  0: "afwezig",
  1: "deel 1",
  2: "aanwezig",
  3: "nacht"
};

function asInt(value: unknown): number | null {
  if (typeof value === "number" && Number.isFinite(value)) return Math.trunc(value);
  if (typeof value === "string" && value.trim() !== "") {
    const n = Number(value);
    if (Number.isFinite(n)) return Math.trunc(n);
  }
  return null;
}

/** Oude standaardlabels worden de nieuwe knopnamen. Eigen tekst blijft. */
export function migrateArmModeName(mode: number, name: string): string {
  const text = name.trim();
  if (!text || text.toLowerCase() === LEGACY_ARM_MODE_NAMES[mode]) {
    return DEFAULT_ARM_MODE_NAMES[mode] ?? `modus ${mode}`;
  }
  return text;
}

function readArmModes(raw: unknown): SatelArmModeStored[] | undefined {
  if (!Array.isArray(raw)) return undefined;
  const modes: SatelArmModeStored[] = [];
  for (const item of raw) {
    if (item == null || typeof item !== "object") continue;
    const row = item as { mode?: unknown; name?: unknown; quiet_exit?: unknown };
    const mode = asInt(row.mode);
    if (mode == null || mode < 0 || mode > 3) continue;
    if (typeof row.name !== "string") continue;
    const name = migrateArmModeName(mode, row.name);
    if (!name) continue;
    modes.push({
      mode,
      name,
      quiet_exit: row.quiet_exit === true
    });
  }
  return modes.length > 0 ? modes : undefined;
}

/** Partities zoals POST /satel-config ze in house.json zet. Knopnamen blijven staan. */
export function sanitizeSatelPartitions(raw: unknown): SatelPartitionStored[] {
  if (!Array.isArray(raw)) return [];
  const out: SatelPartitionStored[] = [];
  for (const item of raw) {
    if (item == null || typeof item !== "object") continue;
    const row = item as Record<string, unknown>;
    const number = asInt(row.number);
    if (number == null || typeof row.name !== "string") continue;
    const part: SatelPartitionStored = {
      number,
      name: row.name
    };
    const modes = readArmModes(row.arm_modes ?? row.armModes);
    if (modes) part.arm_modes = modes;
    if (Array.isArray(row.building_ids)) {
      const ids = row.building_ids
        .map((id) => String(id ?? "").trim())
        .filter((id) => id.length > 0);
      if (ids.length > 0) part.building_ids = ids;
    }
    if (row.visible === false) part.visible = false;
    const follow = asInt(row.follow_partition ?? row.followPartition);
    if (follow != null && follow >= 1 && follow <= 32) {
      part.follow_partition = follow;
    }
    out.push(part);
  }
  return out;
}

/**
 * Een house-PUT mag knoppen niet wissen.
 * De partitie-editor schrijft arm_modes via POST /satel-config.
 * Een stale _house zonder arm_modes zou die knoppen anders weer weggooien.
 */
export function preserveSatelPartitionButtons(
  incoming: HouseConfig,
  previous: HouseConfig
): void {
  const prevParts = previous.satel?.partitions;
  if (!prevParts || prevParts.length === 0) return;
  if (!incoming.satel) {
    incoming.satel = structuredClone(previous.satel);
    return;
  }
  if (!Array.isArray(incoming.satel.partitions) || incoming.satel.partitions.length === 0) {
    incoming.satel.partitions = structuredClone(prevParts);
    return;
  }
  const prevByNum = new Map(prevParts.map((p) => [p.number, p]));
  for (const part of incoming.satel.partitions) {
    const prev = prevByNum.get(part.number);
    if (!prev?.arm_modes || prev.arm_modes.length === 0) continue;
    if (!Array.isArray(part.arm_modes) || part.arm_modes.length === 0) {
      part.arm_modes = structuredClone(prev.arm_modes);
    }
  }
}
