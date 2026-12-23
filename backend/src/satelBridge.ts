/** Satel INTEGRA: de Python-dienst (`satel/app.py`) draait naast de API op
 *  127.0.0.1 en heeft zelf geen login. Alleen deze proxy mag erbij. */
import { spawn, type ChildProcess } from "node:child_process";
import type { Request, Response } from "express";
import { getConfig } from "./config";
import { logger } from "./logger";

const SATEL_URL = (process.env.SATEL_URL ?? "http://127.0.0.1:8001").replace(/\/+$/, "");

let child: ChildProcess | null = null;
let restartDelay = 2_000;
let stopping = false;

function autoStart(): boolean {
  const v = (process.env.SATEL_AUTO_START ?? "").trim().toLowerCase();
  return ["1", "true", "yes", "on"].includes(v);
}

function satelPort(): string {
  try {
    return new URL(SATEL_URL).port || "8001";
  } catch {
    return "8001";
  }
}

function isPlaceholderPartitions(
  partitions: Array<{ number?: number; name?: string }> | undefined
): boolean {
  if (!partitions || partitions.length === 0) return true;
  return (
    partitions.length === 1 &&
    partitions[0]?.number === 1 &&
    partitions[0]?.name === "Geheel huis"
  );
}

/** Push house.json partitions into the Satel service when it has none/placeholder. */
async function seedPartitionsFromHouse(): Promise<void> {
  const houseParts = getConfig().satel?.partitions;
  if (!houseParts || houseParts.length === 0) return;

  let cfg: { partitions?: Array<{ number?: number; name?: string }> } | null =
    null;
  try {
    const res = await fetch(`${SATEL_URL}/satel/config`, {
      signal: AbortSignal.timeout(3_000)
    });
    if (!res.ok) return;
    cfg = (await res.json()) as {
      partitions?: Array<{ number?: number; name?: string }>;
    };
  } catch {
    return;
  }

  if (!isPlaceholderPartitions(cfg?.partitions)) return;

  try {
    const res = await fetch(`${SATEL_URL}/satel/config`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        host: "keep",
        partitions: houseParts.map((p) => ({
          number: p.number,
          name: p.name,
          ...(Array.isArray(p.arm_modes) && p.arm_modes.length > 0
            ? { arm_modes: p.arm_modes }
            : {}),
          ...(Array.isArray(p.building_ids) && p.building_ids.length > 0
            ? { building_ids: p.building_ids }
            : {}),
          ...(p.visible === false ? { visible: false } : {}),
          ...(typeof p.follow_partition === "number"
            ? { follow_partition: p.follow_partition }
            : {})
        }))
      }),
      signal: AbortSignal.timeout(4_000)
    });
    if (res.ok || res.status === 204) {
      logger.info(
        { count: houseParts.length },
        "Satel-partities hersteld uit house.json"
      );
    } else {
      logger.warn(
        { status: res.status },
        "Satel-partities seed uit house.json geweigerd"
      );
    }
  } catch (err) {
    logger.warn({ err }, "Satel-partities seed uit house.json mislukt");
  }
}

function scheduleSeedFromHouse(): void {
  // Dienst start async; probeer een paar keer tot hij luistert.
  const delays = [1_500, 3_000, 6_000, 12_000];
  for (const ms of delays) {
    setTimeout(() => {
      if (stopping) return;
      void seedPartitionsFromHouse();
    }, ms);
  }
}

function launch(): void {
  const python = process.env.SATEL_PYTHON?.trim() || "python3";
  const cwd = process.env.SATEL_DIR?.trim() || process.cwd();
  const proc = spawn(
    python,
    ["-m", "uvicorn", "satel.app:app", "--host", "127.0.0.1", "--port", satelPort()],
    {
      cwd,
      stdio: ["ignore", "pipe", "pipe"],
      windowsHide: true,
      env: {
        ...process.env,
        // Zorg dat de child dezelfde persistente config gebruikt.
        SATEL_CONFIG_PATH:
          process.env.SATEL_CONFIG_PATH?.trim() || "/data/satel-config.json"
      }
    }
  );
  child = proc;
  const pipe = (buf: Buffer) => {
    for (const line of buf.toString("utf8").split(/\r?\n/)) {
      if (line.trim()) logger.info({ satel: line }, "satel");
    }
  };
  proc.stdout?.on("data", pipe);
  proc.stderr?.on("data", pipe);
  proc.on("error", (err) => {
    logger.error({ err, python, cwd }, "Satel-dienst starten mislukt");
  });
  const startedAt = Date.now();
  proc.on("exit", (code, signal) => {
    if (child === proc) child = null;
    if (stopping) return;
    if (Date.now() - startedAt > 60_000) restartDelay = 2_000;
    const delay = restartDelay;
    restartDelay = Math.min(restartDelay * 2, 60_000);
    logger.warn({ code, signal, delayMs: delay }, "Satel-dienst gestopt, herstart");
    setTimeout(() => {
      if (!stopping && !child) {
        launch();
        scheduleSeedFromHouse();
      }
    }, delay);
  });
  logger.info({ cwd, port: satelPort() }, "Satel-dienst gestart door backend");
  scheduleSeedFromHouse();
}

export function startSatelService(): void {
  if (!autoStart() || child) return;
  stopping = false;
  launch();
  process.once("exit", () => {
    stopping = true;
    child?.kill("SIGTERM");
  });
}

/**
 * Fabrieksreset: wis host/PIN/zones/partities in de Satel-dienst.
 * house.json alleen leegmaken is niet genoeg — config staat in satel-config.json.
 */
export async function resetSatelFactoryConfig(): Promise<void> {
  try {
    const res = await fetch(`${SATEL_URL}/satel/config`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        host: "",
        port: 7094,
        password: "",
        pin: "",
        integration_key: "",
        partitions: [{ number: 1, name: "Geheel huis" }],
        zone_mapping: [],
        output_mapping: []
      }),
      signal: AbortSignal.timeout(5_000)
    });
    if (!res.ok && res.status !== 204) {
      logger.warn(
        { status: res.status },
        "Satel fabrieksreset geweigerd door dienst"
      );
      return;
    }
    logger.warn("Satel-config teruggezet (fabrieksreset)");
  } catch (err) {
    logger.warn({ err }, "Satel fabrieksreset mislukt (dienst offline?)");
  }
}

/** `op` → wie mag het. `installer`: verbinding, PIN, sleutel en uitlezen. */
const SATEL_OPS: Record<string, "alarm" | "installer"> = {
  "GET status": "alarm",
  "GET config": "alarm",
  "POST arm": "alarm",
  "POST force-arm": "alarm",
  "POST disarm": "alarm",
  "POST clear-alarm": "alarm",
  "POST bypass": "alarm",
  "POST open-door": "alarm",
  "POST config": "installer",
  "POST pin": "installer",
  "GET discover": "installer"
};

export function satelOpLevel(method: string, op: string): "alarm" | "installer" | null {
  return SATEL_OPS[`${method.toUpperCase()} ${op}`] ?? null;
}

export async function proxySatel(req: Request, res: Response, op: string): Promise<void> {
  const timeoutMs = op === "discover" ? 185_000 : 10_000;
  const hasBody = req.method !== "GET" && req.method !== "HEAD";
  let upstream: globalThis.Response;
  try {
    upstream = await fetch(`${SATEL_URL}/satel/${op}`, {
      method: req.method,
      headers: hasBody ? { "content-type": "application/json" } : undefined,
      body: hasBody ? JSON.stringify(req.body ?? {}) : undefined,
      signal: AbortSignal.timeout(timeoutMs)
    });
  } catch (err) {
    const timedOut = (err as Error)?.name === "TimeoutError";
    logger.warn({ err, op }, "Satel-dienst niet bereikbaar");
    res.status(timedOut ? 504 : 503).json({
      detail: timedOut
        ? "De alarmdienst reageert niet op tijd."
        : "De alarmdienst draait niet op de server."
    });
    return;
  }
  const text = await upstream.text();
  res.status(upstream.status);
  if (!text) {
    res.end();
    return;
  }
  res.type(upstream.headers.get("content-type") ?? "application/json").send(text);
}
