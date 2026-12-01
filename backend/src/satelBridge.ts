/** Satel INTEGRA: de Python-dienst (`satel/app.py`) draait naast de API op
 *  127.0.0.1 en heeft zelf geen login. Alleen deze proxy mag erbij. */
import { spawn, type ChildProcess } from "node:child_process";
import type { Request, Response } from "express";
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

function launch(): void {
  const python = process.env.SATEL_PYTHON?.trim() || "python3";
  const cwd = process.env.SATEL_DIR?.trim() || process.cwd();
  const proc = spawn(
    python,
    ["-m", "uvicorn", "satel.app:app", "--host", "127.0.0.1", "--port", satelPort()],
    { cwd, stdio: ["ignore", "pipe", "pipe"], windowsHide: true }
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
      if (!stopping && !child) launch();
    }, delay);
  });
  logger.info({ cwd, port: satelPort() }, "Satel-dienst gestart door backend");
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

/** `op` → wie mag het. `installer`: verbinding, PIN, sleutel en uitlezen. */
const SATEL_OPS: Record<string, "alarm" | "installer"> = {
  "GET status": "alarm",
  "GET config": "alarm",
  "POST arm": "alarm",
  "POST disarm": "alarm",
  "POST bypass": "alarm",
  "POST config": "installer",
  "POST pin": "installer",
  "GET discover": "installer"
};

export function satelOpLevel(method: string, op: string): "alarm" | "installer" | null {
  return SATEL_OPS[`${method.toUpperCase()} ${op}`] ?? null;
}

export async function proxySatel(req: Request, res: Response, op: string): Promise<void> {
  const timeoutMs = op === "discover" ? 95_000 : 10_000;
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
