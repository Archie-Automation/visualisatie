// Denon/Marantz HEOS CLI driver — TCP port 1255.
// Spec: https://assets.denon.com/documentmaster/us/heos_cli_protocolspecification-version.pdf
//
// Commands: heos://group/cmd?a=b\r\n  → one JSON object per line.
// One shared TCP socket per host:port (household), not per speaker.

import net from "node:net";
import { logger } from "../logger";
import type {
  HeosDevice,
  MediaActivity,
  MediaPreset,
  MediaSearchResult,
  MediaSearchSection,
  MediaState,
  MediaTransport
} from "../types";
import { queryDenonAvrCached } from "./denonAvr";
import { heosActiveActivityIds } from "./heosActivities";

const DEFAULT_PORT = 1255;
/** HEOS Favorites source id (CLI table). */
const SID_FAVORITES = 1028;
/** HEOS Inputs / Aux source id (CLI table). */
const SID_INPUTS = 1027;
const CONNECT_TIMEOUT_MS = 4000;
const CMD_TIMEOUT_MS = 8000;
const HEARTBEAT_MS = 45_000;
const UNDER_PROCESS_RETRY_MS = 200;
const PUSH_POLL_DEBOUNCE_MS = 300;
const RECONNECT_BASE_MS = 1000;
const RECONNECT_MAX_MS = 30_000;

type HeosEnvelope = {
  heos?: {
    command?: string;
    result?: string;
    message?: string;
  };
  payload?: unknown;
};

type HeosPlayer = {
  name?: string;
  pid?: number | string;
  model?: string;
  gid?: number | string;
};

type Pending = {
  command: string;
  resolve: (v: HeosEnvelope) => void;
  reject: (e: Error) => void;
  timer: NodeJS.Timeout;
};

type EventListener = (msg: HeosEnvelope) => void;

function poolKey(host: string, port: number): string {
  return `${host.trim().toLowerCase()}:${port}`;
}

/** Shared CLI connections keyed by host:port. */
const connections = new Map<string, HeosConnection>();

function acquireConnection(host: string, port: number): HeosConnection {
  const key = poolKey(host, port);
  let conn = connections.get(key);
  if (!conn) {
    conn = new HeosConnection(host.trim(), port, key);
    connections.set(key, conn);
  }
  conn.acquire();
  return conn;
}

/** Test-only / shutdown helper. */
export function _heosPoolSizeForTests(): number {
  return connections.size;
}

/**
 * One TCP session for a HEOS household endpoint.
 * All `HeosDriver` instances with the same host:port share this socket.
 */
class HeosConnection {
  private refs = 0;
  private socket: net.Socket | null = null;
  private buffer = "";
  private queue: Array<() => void> = [];
  private busy = false;
  private pending: Pending | null = null;
  private connecting: Promise<void> | null = null;
  private heartbeatTimer: NodeJS.Timeout | null = null;
  private reconnectTimer: NodeJS.Timeout | null = null;
  private reconnectAttempt = 0;
  private closed = false;
  private listeners = new Set<EventListener>();

  constructor(
    readonly host: string,
    readonly port: number,
    readonly key: string
  ) {}

  acquire(): void {
    this.closed = false;
    this.refs += 1;
    void this.ensureConnected().catch((err) => {
      logger.debug({ err, host: this.host }, "heos initial connect failed");
    });
  }

  release(): void {
    this.refs = Math.max(0, this.refs - 1);
    if (this.refs > 0) return;
    this.closed = true;
    this.stopHeartbeat();
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
    this.dropSocket(false);
    connections.delete(this.key);
  }

  onEvent(listener: EventListener): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  cmd(path: string): Promise<HeosEnvelope> {
    return new Promise((resolve, reject) => {
      this.queue.push(() => {
        void this.runCmd(path, resolve, reject);
      });
      this.pump();
    });
  }

  private pump(): void {
    if (this.busy) return;
    const next = this.queue.shift();
    if (!next) return;
    this.busy = true;
    next();
  }

  private async runCmd(
    path: string,
    resolve: (v: HeosEnvelope) => void,
    reject: (e: Error) => void
  ): Promise<void> {
    try {
      await this.ensureConnected();
      const command = path.replace(/^heos:\/\//, "");
      const line = `heos://${command}\r\n`;
      const sock = this.socket;
      if (!sock) throw new Error("HEOS: niet verbonden");

      const timer = setTimeout(() => {
        if (this.pending?.command === command) {
          this.pending = null;
          reject(new Error(`HEOS timeout: ${command}`));
          this.busy = false;
          this.pump();
        }
      }, CMD_TIMEOUT_MS);

      this.pending = {
        command,
        resolve: (v) => {
          clearTimeout(timer);
          resolve(v);
          this.busy = false;
          this.pump();
        },
        reject: (e) => {
          clearTimeout(timer);
          reject(e);
          this.busy = false;
          this.pump();
        },
        timer
      };
      sock.write(line, "utf8");
    } catch (err) {
      reject(err instanceof Error ? err : new Error(String(err)));
      this.busy = false;
      this.pump();
    }
  }

  private ensureConnected(): Promise<void> {
    if (this.closed) return Promise.reject(new Error("HEOS connection closed"));
    // Socket-first: while afterConnect() awaits register_for_change_events,
    // `connecting` is still set — returning that promise would deadlock.
    if (this.socket && !this.socket.destroyed) return Promise.resolve();
    if (this.connecting) return this.connecting;

    this.connecting = new Promise<void>((resolve, reject) => {
      const sock = net.connect({ host: this.host, port: this.port });
      const timer = setTimeout(() => {
        sock.destroy();
        this.connecting = null;
        reject(new Error(`HEOS connect timeout ${this.host}:${this.port}`));
      }, CONNECT_TIMEOUT_MS);

      sock.setEncoding("utf8");
      sock.on("connect", () => {
        clearTimeout(timer);
        this.socket = sock;
        this.reconnectAttempt = 0;
        void this.afterConnect()
          .then(() => {
            this.connecting = null;
            resolve();
          })
          .catch((err) => {
            this.connecting = null;
            this.dropSocket(true);
            reject(err);
          });
      });
      sock.on("data", (chunk: string) => this.onData(chunk));
      sock.on("error", (err) => {
        clearTimeout(timer);
        logger.debug({ err, host: this.host }, "heos socket error");
        const wasConnecting = this.connecting != null;
        this.dropSocket(true);
        if (wasConnecting) {
          this.connecting = null;
          reject(err);
        }
      });
      sock.on("close", () => {
        this.dropSocket(true);
      });
    });
    return this.connecting;
  }

  private async afterConnect(): Promise<void> {
    // Must register before relying on push events; also after every reconnect.
    await this.cmd("system/register_for_change_events?enable=on");
    this.startHeartbeat();
    logger.info(
      { host: this.host, port: this.port, refs: this.refs },
      "heos: CLI connected"
    );
  }

  private startHeartbeat(): void {
    this.stopHeartbeat();
    this.heartbeatTimer = setInterval(() => {
      void this.cmd("system/heart_beat").catch((err) => {
        logger.debug({ err, host: this.host }, "heos heartbeat failed");
        this.dropSocket(true);
      });
    }, HEARTBEAT_MS);
  }

  private stopHeartbeat(): void {
    if (this.heartbeatTimer) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = null;
    }
  }

  private scheduleReconnect(): void {
    if (this.closed || this.refs <= 0) return;
    if (this.reconnectTimer || this.connecting) return;
    if (this.socket && !this.socket.destroyed) return;

    const exp = Math.min(
      RECONNECT_MAX_MS,
      RECONNECT_BASE_MS * 2 ** this.reconnectAttempt
    );
    const jitter = Math.floor(Math.random() * 250);
    const delay = exp + jitter;
    this.reconnectAttempt += 1;
    logger.info(
      { host: this.host, attempt: this.reconnectAttempt, delay },
      "heos: reconnect scheduled"
    );
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      void this.ensureConnected().catch((err) => {
        logger.debug({ err, host: this.host }, "heos reconnect failed");
        this.scheduleReconnect();
      });
    }, delay);
  }

  private onData(chunk: string): void {
    this.buffer += chunk;
    let idx: number;
    while ((idx = this.buffer.indexOf("\n")) >= 0) {
      let line = this.buffer.slice(0, idx);
      this.buffer = this.buffer.slice(idx + 1);
      if (line.endsWith("\r")) line = line.slice(0, -1);
      line = line.trim();
      if (!line) continue;
      let parsed: HeosEnvelope;
      try {
        parsed = JSON.parse(line) as HeosEnvelope;
      } catch {
        continue;
      }
      this.handleMessage(parsed);
    }
  }

  private handleMessage(msg: HeosEnvelope): void {
    const cmd = (msg.heos?.command ?? "").replace(/\s+/g, "");
    const cmdBase = (cmd.split("?")[0] ?? cmd).toLowerCase();

    // Fan-out change events (and any unmatched traffic) to drivers.
    const isEvent =
      cmdBase.includes("event/") ||
      cmdBase.endsWith("_changed") ||
      /_changed$/i.test(cmdBase);
    if (isEvent || !this.pending) {
      for (const listener of this.listeners) {
        try {
          listener(msg);
        } catch (err) {
          logger.debug({ err }, "heos event listener failed");
        }
      }
    }

    const pending = this.pending;
    if (!pending) return;

    const want = pending.command.replace(/^heos:\/\//, "").replace(/\s+/g, "");
    const wantBase = want.split("?")[0] ?? want;
    if (cmdBase !== wantBase.toLowerCase() && cmd !== want) {
      return;
    }

    const result = (msg.heos?.result ?? "").toLowerCase();
    const message = msg.heos?.message ?? "";
    if (result === "fail" && /command under process/i.test(message)) {
      const path = pending.command;
      const { resolve, reject } = pending;
      this.pending = null;
      clearTimeout(pending.timer);
      this.busy = false;
      setTimeout(() => {
        void this.cmd(path).then(resolve).catch(reject);
      }, UNDER_PROCESS_RETRY_MS);
      return;
    }
    if (result === "fail") {
      this.pending = null;
      pending.reject(new Error(`HEOS fail: ${message || cmd}`));
      return;
    }
    this.pending = null;
    pending.resolve(msg);
  }

  private dropSocket(scheduleReconnect: boolean): void {
    this.stopHeartbeat();
    const sock = this.socket;
    this.socket = null;
    this.buffer = "";
    if (sock && !sock.destroyed) {
      try {
        sock.destroy();
      } catch {
        /* ignore */
      }
    }
    if (this.pending) {
      const p = this.pending;
      this.pending = null;
      clearTimeout(p.timer);
      p.reject(new Error("HEOS verbinding verbroken"));
      this.busy = false;
      this.pump();
    }
    if (scheduleReconnect) this.scheduleReconnect();
  }
}

export class HeosDriver {
  readonly deviceId: string;
  readonly brand = "heos" as const;

  private readonly device: HeosDevice;
  private readonly host: string;
  private readonly port: number;
  private readonly playerName: string | undefined;
  private readonly conn: HeosConnection;
  private readonly unsubEvent: () => void;

  private pid: number | null = null;
  private pushListener: (() => void) | null = null;
  private pushTimer: NodeJS.Timeout | null = null;
  private disposed = false;
  private activities: MediaActivity[] = [];
  private activitiesAt = 0;

  constructor(device: HeosDevice) {
    this.device = device;
    this.deviceId = device.id;
    this.host = device.heos.host.trim();
    this.port = device.heos.port ?? DEFAULT_PORT;
    const p = device.heos.player?.trim();
    this.playerName = p && p.length ? p : undefined;
    this.conn = acquireConnection(this.host, this.port);
    this.unsubEvent = this.conn.onEvent((msg) => this.onConnEvent(msg));
  }

  /** MediaManager: schedule a soft re-poll when HEOS pushes a change for our pid. */
  setPushListener(listener: (() => void) | null): void {
    this.pushListener = listener;
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    this.unsubEvent();
    if (this.pushTimer) clearTimeout(this.pushTimer);
    this.pushListener = null;
    this.conn.release();
  }

  get hostAddr(): string {
    return this.host;
  }
  get portNum(): number {
    return this.port;
  }

  sameConnectionAs(other: HeosDevice): boolean {
    const oHost = other.heos.host.trim();
    const oPort = other.heos.port ?? DEFAULT_PORT;
    const oPlayer = other.heos.player?.trim() || undefined;
    return (
      oHost === this.host &&
      oPort === this.port &&
      oPlayer === this.playerName
    );
  }

  async poll(): Promise<MediaState> {
    const state: MediaState = {
      deviceId: this.device.id,
      brand: "heos",
      online: false,
      transport: "stopped"
    };
    try {
      const pid = await this.resolvePid();
      const [play, now, vol, mute, groups, avr, activities] = await Promise.all([
        this.cmd(`player/get_play_state?pid=${pid}`),
        this.cmd(`player/get_now_playing_media?pid=${pid}`),
        this.cmd(`player/get_volume?pid=${pid}`),
        this.cmd(`player/get_mute?pid=${pid}`),
        this.cmd("group/get_groups").catch(() => null),
        queryDenonAvrCached(this.host),
        this.ensureActivities()
      ]);

      const transport = mapTransport(msgField(play.heos?.message, "state"));
      const level = numField(msgField(vol.heos?.message, "level"));
      const muted = msgField(mute.heos?.message, "state") === "on";
      const np = (now.payload ?? {}) as Record<string, unknown>;
      const song = str(np.song);
      const station = str(np.station);
      const artist = str(np.artist);
      const album = str(np.album);
      const image = str(np.image_url);
      const mid = str(np.mid);
      const type = str(np.type);

      let title: string | undefined;
      let art: string | undefined;
      let source: string | undefined;
      if (transport === "stopped") {
        title = undefined;
      } else {
        title = song || station;
        art = proxyArt(image);
        source = type || station;
      }

      let groupRole: MediaState["groupRole"] = "standalone";
      let groupCoordinatorId: string | undefined;
      const gid = this.findGid(groups, pid);
      if (gid != null) {
        groupRole = "member";
        groupCoordinatorId = String(gid);
      }

      return {
        ...state,
        online: true,
        transport,
        title,
        artist: transport === "stopped" ? undefined : artist,
        album: transport === "stopped" ? undefined : album,
        albumArt: art,
        source,
        volume: level,
        muted,
        currentUri: mid,
        groupRole,
        groupCoordinatorId,
        activities,
        activeActivityIds: heosActiveActivityIds({
          currentUri: mid,
          quick: avr.quick
        }),
        lastUpdate: new Date().toISOString()
      };
    } catch (err) {
      logger.debug({ err, id: this.device.id }, "heos poll failed");
      // Do not tear down the shared household socket on a single poll miss.
      return state;
    }
  }

  async listPresets(): Promise<MediaPreset[]> {
    const out: MediaPreset[] = [];
    try {
      await this.resolvePid();
      const fav = await this.cmd(`browse/browse?sid=${SID_FAVORITES}`);
      const items = Array.isArray(fav.payload) ? fav.payload : [];
      let i = 0;
      for (const raw of items) {
        i += 1;
        const it = raw as Record<string, unknown>;
        const name = str(it.name) ?? str(it.station) ?? `Favorite ${i}`;
        const mid = str(it.mid) ?? String(i);
        const image = str(it.image_url);
        out.push({
          id: String(i),
          name,
          image: proxyArt(image),
          uri: mid
        });
      }
    } catch (err) {
      logger.debug({ err, id: this.device.id }, "heos favorites failed");
    }

    try {
      const inputs = await this.cmd(`browse/browse?sid=${SID_INPUTS}`);
      const items = Array.isArray(inputs.payload) ? inputs.payload : [];
      for (const raw of items) {
        const it = raw as Record<string, unknown>;
        const name = str(it.name) ?? str(it.mid);
        const mid = str(it.mid);
        if (!name || !mid) continue;
        // mid is typically "inputs/hdmi_1" — play via browse/play_input.
        out.push({
          id: `input:${mid}`,
          name,
          uri: mid
        });
      }
    } catch (err) {
      logger.debug({ err, id: this.device.id }, "heos inputs browse failed");
    }
    return out;
  }

  /** Quick Selects when the receiver lists them, otherwise the hardware inputs. */
  async listActivities(force = false): Promise<MediaActivity[]> {
    if (!force && this.activitiesAt > 0 && Date.now() - this.activitiesAt < 60_000) {
      return this.activities;
    }
    const out: MediaActivity[] = [];
    try {
      const pid = await this.resolvePid();
      const res = await this.cmd(`player/get_quickselects?pid=${pid}`);
      const items = Array.isArray(res.payload) ? res.payload : [];
      for (const raw of items) {
        const it = raw as Record<string, unknown>;
        const id = Number(it.id);
        const name = str(it.name);
        if (!Number.isFinite(id) || id < 1 || id > 6 || !name) continue;
        out.push({ id: `quick:${Math.trunc(id)}`, name });
      }
    } catch (err) {
      logger.debug({ err, id: this.device.id }, "heos quick selects failed");
    }
    if (out.length === 0) {
      try {
        const inputs = await this.cmd(`browse/browse?sid=${SID_INPUTS}`);
        const items = Array.isArray(inputs.payload) ? inputs.payload : [];
        for (const raw of items) {
          const it = raw as Record<string, unknown>;
          const name = str(it.name) ?? str(it.mid);
          const mid = str(it.mid);
          if (!name || !mid) continue;
          out.push({ id: `input:${mid}`, name });
        }
      } catch (err) {
        logger.debug({ err, id: this.device.id }, "heos activity inputs failed");
      }
    }
    this.activities = out;
    this.activitiesAt = Date.now();
    return this.activities;
  }

  private async ensureActivities(): Promise<MediaActivity[]> {
    try {
      return await this.listActivities(false);
    } catch {
      return this.activities;
    }
  }

  async play(): Promise<void> {
    const pid = await this.resolvePid();
    await this.cmd(`player/set_play_state?pid=${pid}&state=play`);
  }
  async pause(): Promise<void> {
    const pid = await this.resolvePid();
    await this.cmd(`player/set_play_state?pid=${pid}&state=pause`);
  }
  async stop(): Promise<void> {
    const pid = await this.resolvePid();
    await this.cmd(`player/set_play_state?pid=${pid}&state=stop`);
  }
  async next(): Promise<void> {
    const pid = await this.resolvePid();
    await this.cmd(`player/play_next?pid=${pid}`);
  }
  async previous(): Promise<void> {
    const pid = await this.resolvePid();
    await this.cmd(`player/play_previous?pid=${pid}`);
  }
  async setVolume(v: number): Promise<void> {
    const pid = await this.resolvePid();
    const level = Math.max(0, Math.min(100, Math.round(v)));
    await this.cmd(`player/set_volume?pid=${pid}&level=${level}`);
  }
  async setMuted(muted: boolean): Promise<void> {
    const pid = await this.resolvePid();
    await this.cmd(
      `player/set_mute?pid=${pid}&state=${muted ? "on" : "off"}`
    );
  }

  /** Favorites slot (1-based), `quick:N`, or `input:…` / raw input name. */
  async playPreset(id: string, _uri?: string): Promise<void> {
    const raw = id.trim();
    if (raw.startsWith("quick:")) {
      await this.playQuickSelect(Number(raw.slice("quick:".length)));
      return;
    }
    if (raw.startsWith("input:")) {
      await this.playInput(raw.slice("input:".length));
      return;
    }
    if (raw.startsWith("inputs/")) {
      await this.playInput(raw);
      return;
    }
    const pid = await this.resolvePid();
    const n = Number(raw);
    if (!Number.isFinite(n) || n < 1) {
      throw new Error(`invalid HEOS preset id: ${id}`);
    }
    await this.cmd(`browse/play_preset?pid=${pid}&preset=${Math.trunc(n)}`);
  }

  /** Recall a Denon Quick Select (1–6). */
  async playQuickSelect(id: number): Promise<void> {
    const n = Math.trunc(id);
    if (!Number.isFinite(n) || n < 1 || n > 6) {
      throw new Error(`invalid HEOS quick select: ${id}`);
    }
    const pid = await this.resolvePid();
    await this.cmd(`player/play_quickselect?pid=${pid}&id=${n}`);
  }

  /** Select a hardware input (HDMI, AUX, optical, …). */
  async playInput(input: string): Promise<void> {
    const pid = await this.resolvePid();
    let name = input.trim();
    if (!name) throw new Error("HEOS input ontbreekt");
    if (!name.startsWith("inputs/")) name = `inputs/${name}`;
    await this.cmd(
      `browse/play_input?pid=${pid}&input=${encodeURIComponent(name)}`
    );
  }

  async playRef(ref: string): Promise<void> {
    const r = ref.trim();
    if (!r) return;
    if (r.startsWith("preset:")) {
      await this.playPreset(r.slice("preset:".length));
      return;
    }
    if (r.startsWith("quick:")) {
      await this.playQuickSelect(Number(r.slice("quick:".length)));
      return;
    }
    if (r.startsWith("input:")) {
      await this.playInput(r.slice("input:".length));
      return;
    }
    if (r.startsWith("inputs/")) {
      await this.playInput(r);
      return;
    }
    if (/^\d+$/.test(r)) {
      await this.playPreset(r);
      return;
    }
    const pid = await this.resolvePid();
    await this.cmd(
      `browse/play_stream?pid=${pid}&sid=${SID_FAVORITES}&mid=${encodeURIComponent(r)}`
    );
  }

  async search(term: string): Promise<MediaSearchSection[]> {
    const q = term.trim().toLowerCase();
    if (!q) return [];
    try {
      const presets = await this.listPresets();
      const favHits: MediaSearchResult[] = [];
      const inputHits: MediaSearchResult[] = [];
      for (const p of presets) {
        if (!p.name.toLowerCase().includes(q)) continue;
        if (p.id.startsWith("input:")) {
          inputHits.push({
            id: p.id,
            kind: "favorite",
            title: p.name,
            image: p.image,
            playRef: p.id
          });
        } else {
          favHits.push({
            id: `preset:${p.id}`,
            kind: "favorite",
            title: p.name,
            image: p.image,
            playRef: `preset:${p.id}`
          });
        }
      }
      const sections: MediaSearchSection[] = [];
      if (favHits.length) {
        sections.push({ title: "HEOS Favorites", results: favHits });
      }
      if (inputHits.length) {
        sections.push({ title: "HEOS Inputs", results: inputHits });
      }
      return sections;
    } catch {
      return [];
    }
  }

  /**
   * Make this player follow `leaderPid` (or leave group if alone).
   * HEOS: group/set_group?pid=leader,member1,…  /  pid=alone → ungroup.
   */
  async setGroup(leaderPid: number, memberPids: number[]): Promise<void> {
    const ids = [leaderPid, ...memberPids.filter((p) => p !== leaderPid)];
    await this.cmd(`group/set_group?pid=${ids.join(",")}`);
  }

  async leaveGroupAlone(): Promise<void> {
    const pid = await this.resolvePid();
    await this.cmd(`group/set_group?pid=${pid}`);
  }

  async getPid(): Promise<number> {
    return this.resolvePid();
  }

  get spotifyTargetName(): string {
    return this.device.name?.trim() || this.device.id;
  }

  async spotifyTargetCandidates(): Promise<string[]> {
    const out: string[] = [];
    if (this.playerName) out.push(this.playerName);
    const name = this.device.name?.trim();
    if (name) out.push(name);
    try {
      const players = await this.getPlayers();
      for (const p of players) {
        const n = p.name?.trim();
        if (n) out.push(n);
      }
    } catch {
      /* ignore */
    }
    return [...new Set(out)];
  }

  /* --------------------------- TCP / CLI --------------------------- */

  private cmd(path: string): Promise<HeosEnvelope> {
    return this.conn.cmd(path);
  }

  private onConnEvent(msg: HeosEnvelope): void {
    if (!this.pushListener || this.pid == null) return;
    const message = msg.heos?.message ?? "";
    const eventPid = numField(msgField(message, "pid"));
    if (eventPid == null || eventPid !== this.pid) return;
    if (this.pushTimer) clearTimeout(this.pushTimer);
    this.pushTimer = setTimeout(() => {
      this.pushTimer = null;
      this.pushListener?.();
    }, PUSH_POLL_DEBOUNCE_MS);
  }

  private async resolvePid(): Promise<number> {
    if (this.pid != null) return this.pid;
    const players = await this.getPlayers();
    if (!players.length) throw new Error("HEOS: geen spelers gevonden");
    let match: HeosPlayer | undefined;
    if (this.playerName) {
      const want = this.playerName.toLowerCase();
      match = players.find((p) => (p.name ?? "").toLowerCase() === want);
      if (!match) {
        match = players.find((p) =>
          (p.name ?? "").toLowerCase().includes(want)
        );
      }
    }
    const chosen = match ?? players[0];
    const pid = Number(chosen?.pid);
    if (!Number.isFinite(pid)) throw new Error("HEOS: ongeldige player id");
    this.pid = pid;
    return pid;
  }

  private async getPlayers(): Promise<HeosPlayer[]> {
    const res = await this.cmd("player/get_players");
    const payload = res.payload;
    if (!Array.isArray(payload)) return [];
    return payload as HeosPlayer[];
  }

  private findGid(groupsRes: HeosEnvelope | null, pid: number): number | null {
    if (!groupsRes || !Array.isArray(groupsRes.payload)) return null;
    for (const g of groupsRes.payload as Array<Record<string, unknown>>) {
      const players = g.players;
      if (!Array.isArray(players)) continue;
      for (const p of players) {
        const pp = p as HeosPlayer;
        if (Number(pp.pid) === pid) {
          const gid = Number(g.gid);
          return Number.isFinite(gid) ? gid : null;
        }
      }
    }
    return null;
  }
}

/* ------------------------------ helpers ----------------------------- */

function msgField(message: string | undefined, key: string): string | undefined {
  if (!message) return undefined;
  // Plain status text such as "command under process" has no query pairs.
  if (!message.includes("=")) return undefined;
  try {
    const params = new URLSearchParams(message);
    const v = params.get(key);
    return v === null || v === "" ? undefined : v;
  } catch {
    return undefined;
  }
}

function numField(v: string | undefined): number | undefined {
  if (v === undefined) return undefined;
  const n = Number(v);
  return Number.isFinite(n) ? n : undefined;
}

function str(v: unknown): string | undefined {
  if (typeof v === "string" && v.trim()) return v.trim();
  if (typeof v === "number" && Number.isFinite(v)) return String(v);
  return undefined;
}

function mapTransport(s: string | undefined): MediaTransport {
  const v = (s ?? "").toLowerCase();
  if (v === "play") return "playing";
  if (v === "pause") return "paused";
  return "stopped";
}

function proxyArt(url?: string): string | undefined {
  if (!url || !/^https?:\/\//i.test(url)) return undefined;
  return `/api/media-art?u=${encodeURIComponent(url)}`;
}

/** Installer connectivity check — TCP + get_players. */
export async function probeHeos(
  host: string,
  port = DEFAULT_PORT
): Promise<{ ok: boolean; error?: string; players?: string[] }> {
  const h = host.trim();
  if (!h) return { ok: false, error: "Host ontbreekt." };
  const p = Number.isFinite(port) ? Math.trunc(port) : DEFAULT_PORT;

  return new Promise((resolve) => {
    const sock = net.connect({ host: h, port: p });
    let buf = "";
    const done = (r: { ok: boolean; error?: string; players?: string[] }) => {
      try {
        sock.destroy();
      } catch {
        /* ignore */
      }
      resolve(r);
    };
    const timer = setTimeout(
      () => done({ ok: false, error: "Timeout — geen HEOS op dit adres." }),
      CONNECT_TIMEOUT_MS
    );

    sock.setEncoding("utf8");
    sock.on("connect", () => {
      sock.write("heos://player/get_players\r\n", "utf8");
    });
    sock.on("data", (chunk: string) => {
      buf += chunk;
      const lines = buf.split(/\r?\n/);
      buf = lines.pop() ?? "";
      for (const line of lines) {
        const t = line.trim();
        if (!t) continue;
        try {
          const msg = JSON.parse(t) as HeosEnvelope;
          const cmd = (msg.heos?.command ?? "").replace(/\s+/g, "");
          if (!cmd.includes("player/get_players")) continue;
          clearTimeout(timer);
          if ((msg.heos?.result ?? "").toLowerCase() === "fail") {
            done({
              ok: false,
              error: msg.heos?.message || "HEOS weigerde get_players."
            });
            return;
          }
          const names: string[] = [];
          if (Array.isArray(msg.payload)) {
            for (const pl of msg.payload as HeosPlayer[]) {
              if (pl.name) names.push(String(pl.name));
            }
          }
          done({ ok: true, players: names });
          return;
        } catch {
          /* keep reading */
        }
      }
    });
    sock.on("error", (err) => {
      clearTimeout(timer);
      done({
        ok: false,
        error: err instanceof Error ? err.message : "Verbinding mislukt."
      });
    });
  });
}
