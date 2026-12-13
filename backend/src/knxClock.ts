/**
 * KNX tijd/datum-master: stuurt de serverklok (project-tijdzone) naar
 * house.knx.timeGa (DPT 10.001) en/of dateGa (DPT 11.001) wanneer gezet.
 * Leeg = uit. Geen bus→server sync.
 */
import { getConfig } from "./config";
import { logger } from "./logger";
import type { KnxBus } from "./knxBus";

export type KnxClockHandle = {
  /** Direct opnieuw pushen (na connect / config-save). */
  pushNow(opts?: { forceDate?: boolean }): void;
  stop(): void;
};

type WallParts = {
  year: number;
  month: number; // 1..12
  day: number;
  hour: number;
  minute: number;
  second: number;
  /** KNX: 1=ma … 7=zo */
  dow: number;
};

const DOW_MAP: Record<string, number> = {
  Mon: 1,
  Tue: 2,
  Wed: 3,
  Thu: 4,
  Fri: 5,
  Sat: 6,
  Sun: 7
};

function wallParts(tz: string, now = new Date()): WallParts {
  const fmt = new Intl.DateTimeFormat("en-GB", {
    timeZone: tz,
    weekday: "short",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23"
  });
  const bag: Record<string, string> = {};
  for (const p of fmt.formatToParts(now)) {
    if (p.type !== "literal") bag[p.type] = p.value;
  }
  const dow = DOW_MAP[bag.weekday ?? ""] ?? 0;
  return {
    year: Number(bag.year),
    month: Number(bag.month),
    day: Number(bag.day),
    hour: Number(bag.hour),
    minute: Number(bag.minute),
    second: Number(bag.second),
    dow
  };
}

/** DPT 10.001: day-of-week (1–7) + hour/min/sec. */
export function encodeDpt10(p: WallParts): Buffer {
  const hour = Math.max(0, Math.min(23, p.hour | 0));
  const minute = Math.max(0, Math.min(59, p.minute | 0));
  const second = Math.max(0, Math.min(59, p.second | 0));
  const dow = Math.max(0, Math.min(7, p.dow | 0));
  return Buffer.from([(dow << 5) | hour, minute, second]);
}

/** DPT 11.001: day, month, year-offset. */
export function encodeDpt11(p: WallParts): Buffer {
  const day = Math.max(1, Math.min(31, p.day | 0));
  const month = Math.max(1, Math.min(12, p.month | 0));
  const year = p.year | 0;
  const y = year - (year >= 2000 ? 2000 : 1900);
  return Buffer.from([day, month, y & 0x7f]);
}

let activeClock: KnxClockHandle | null = null;

/** Na house-save / reload: opnieuw pushen (nieuwe GAs of tijdzone). */
export function pushKnxClockNow(): void {
  activeClock?.pushNow({ forceDate: true });
}

export function startKnxClock(bus: KnxBus): KnxClockHandle {
  let timer: ReturnType<typeof setInterval> | null = null;
  let lastDateKey = "";
  let pushing = false;

  const pushNow = (opts?: { forceDate?: boolean }) => {
    if (pushing) return;
    const cfg = getConfig();
    if (cfg.knx?.enabled === false) return;
    const timeGa = cfg.knx?.timeGa?.trim();
    const dateGa = cfg.knx?.dateGa?.trim();
    if (!timeGa && !dateGa) return;
    if (!bus.connected) return;

    const tz = cfg.project?.timezone?.trim() || "Europe/Amsterdam";
    const parts = wallParts(tz);
    const dateKey = `${parts.year}-${parts.month}-${parts.day}`;

    pushing = true;
    void (async () => {
      try {
        if (timeGa) {
          await bus.writeRaw(timeGa, encodeDpt10(parts), 24);
        }
        if (dateGa && (opts?.forceDate || dateKey !== lastDateKey)) {
          await bus.writeRaw(dateGa, encodeDpt11(parts), 24);
          lastDateKey = dateKey;
        }
      } catch (err) {
        logger.warn({ err, timeGa, dateGa }, "KNX tijd/datum schrijven mislukt");
      } finally {
        pushing = false;
      }
    })();
  };

  const onConnected = () => {
    lastDateKey = "";
    pushNow({ forceDate: true });
  };
  bus.on("connected", onConnected);

  // Elke minuut; datum opnieuw bij dagwissel.
  timer = setInterval(() => pushNow(), 60_000);
  if (bus.connected) pushNow({ forceDate: true });

  const handle: KnxClockHandle = {
    pushNow,
    stop() {
      if (timer) clearInterval(timer);
      timer = null;
      bus.off("connected", onConnected);
      if (activeClock === handle) activeClock = null;
    }
  };
  activeClock = handle;
  return handle;
}
