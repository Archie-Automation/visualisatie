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
 * Een house-PUT mag partities en knoppen niet terugzetten.
 * De partitie-editor schrijft ze via POST /satel-config, vlak vóór de PUT.
 * Die POST verhoogt configVersion. De PUT komt daarna vaak binnen met een
 * stale _house: oude arm_modes, of helemaal geen knoppen. Alleen ontbrekende
 * knoppen terugzetten is niet genoeg — oude namen overschrijven de nieuwe.
 */
export function preserveSatelPartitionButtons(
  incoming: HouseConfig,
  previous: HouseConfig
): void {
  const prevSatel = previous.satel;
  const prevParts = prevSatel?.partitions;
  if (!prevSatel || !prevParts || prevParts.length === 0) return;
  const enabled = incoming.satel?.enabled ?? prevSatel.enabled;
  incoming.satel = {
    ...structuredClone(prevSatel),
    ...(incoming.satel ?? {}),
    enabled,
    partitions: structuredClone(prevParts)
  };
}
