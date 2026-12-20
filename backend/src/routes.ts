import { randomUUID } from "node:crypto";
import fs from "node:fs";
import { Router } from "express";
import { z } from "zod";
import {
  authenticate,
  factoryPasswordActive,
  peekToken,
  setOwnPassword,
  setOwnPasswordAndRevoke,
  canEditScenes,
  canLearnKnxScenes,
  canReleaseIntercom,
  canViewIntercom,
  currentUser,
  requireAuth,
  requireInstaller,
  requireStaff,
  writeSessionCookie,
  type AuthedRequest
} from "./auth";
import { loginAllowed, loginFailed, loginSucceeded } from "./loginRateLimit";
import { scenePayloadAllowed, schedulePayloadAllowed } from "./sceneAcl";
import { filterStatesForUser } from "./stateAcl";
import { isInstallerRole, isStaffRole, normalizeRole } from "./roles";
import { proxySatel, resetSatelFactoryConfig, satelOpLevel } from "./satelBridge";
import {
  assertUsersMutation,
  canonicalizeStoredUser,
  filterConfigForUser,
  houseFunctionAllowed,
  userMayUseDevice,
  aclAllows
} from "./userAccess";
import {
  collectAllGAs,
  findRoom,
  findScene,
  getConfig,
  getConfigVersion,
  loadConfig,
  persistConfig,
  readConfigFileText,
  readFactoryHouseJson,
  updateConfig,
  walkDevices
} from "./config";
import { CommandSchema, dispatch } from "./commands";
import { findLogDef, viewerCanSeeLog, viewerLogDefs } from "./logDefs";
import type { LogStore } from "./logStore";
import type { LogSamplerHandle } from "./logSampler";
import { hvacSwitchLock } from "./hvacSwitchLock";
import { fireplaceVirtual } from "./fireplaceVirtual";
import { wtwRuntime } from "./wtwRuntime";
import { energyRuntime } from "./energy/runtime";
import { probeHeos } from "./media/heos";
import { probeSonos } from "./media/sonos";
import * as spotify from "./media/spotify";
import type { KnxBus } from "./knxBus";
import { logger } from "./logger";
import { runScene } from "./scenes";
import { logicReschedule } from "./logicRuntime";
import {
  attachKnxSceneLearn,
  getListenStatus,
  learnKnxScene,
  startListen,
  stopListen,
  storeKnxScene,
  forgetKnxRoomScene
} from "./knxSceneLearn";
import type { SchedulerHandle } from "./scheduler";
import { pushKnxClockNow } from "./knxClock";
import type {
  CameraDevice,
  HouseConfig,
  IntercomDevice,
  Scene,
  Schedule,
  User
} from "./types";
import { appVersionInfo } from "./version";
import {
  clearGithubLatestCache,
  getGithubLatest,
  isUpdateAvailableOnGithub,
  normalizeUpdateChannel
} from "./githubLatest";
import { cachedApkVersionLabel, sendAndroidApk, warmAndroidApk } from "./apkDownload";
import { readServerUpdateStatus, requestServerUpdate } from "./serverUpdate";
import {
  knxAlarmArm,
  knxAlarmBypass,
  knxAlarmDisarm,
  knxAlarmStatus
} from "./knxAlarm";
import { confirmHostNetworkIfReached, readHostNetwork, requestHostNetwork } from "./hostNetwork";
import {
  normalizeEnrollCode,
  readRemoteEnrollStatus,
  requestRemoteEnroll
} from "./remoteEnroll";
import {
  cameraPath,
  collectCameras,
  collectIntercoms,
  collectListedIntercoms,
  findOverviewCamera,
  intercomListedAsCamera,
  publicCamera,
  publicIntercom,
  publicOverviewCamera,
  writeGo2rtcConfig
} from "./cameras";
import {
  captureIntercomStill,
  clearAllIntercomCaptures,
  deleteIntercomCapture,
  listIntercomCaptures,
  readIntercomCaptureJpeg
} from "./intercomCaptures";
import {
  refreshSnapshotCache,
  serveSnapshotFromCache,
  snapshotCache,
  triggerBackgroundSnapshotRefresh,
  warmGo2rtcProducer
} from "./cameraSnapshot";
import { syncGo2rtcProcessAfterConfigWritten } from "./go2rtcSpawn";
import { rewriteHlsPlaylist } from "./hlsRewrite";
import { isMediaPlaylist, primeHlsPlaylist } from "./hlsKeyframe";
import { openWarmHls } from "./hlsWarm";
import { hlsUpstreamPathAllowed } from "./hlsPathGuard";
import { doorbirdMakeCall } from "./doorbirdRelease";
import {
  detectLanInterface,
  iceBundleFor,
  remoteUrl,
  serverId
} from "./remoteAccess";
import { invitedGateId, isLoopbackAddress, isRemoteFacing } from "./remoteGate";
import {
  claimPairCode,
  createPairCode,
  issueSessionForUser,
  listSessions,
  parseSessionKind,
  refreshAccess,
  revokeAllForUser,
  revokeRefreshToken,
  revokeSession,
  sessionKindOf,
  sessionLive,
  setSessionKind
} from "./sessions";
import { pushClientConfig, pushEnabled, pushRing, registerToken, unregisterToken } from "./push";
import { probeCameraStreams } from "./cameraProbe";
import {
  parseKnxExport,
  persistGaCatalog,
  loadGaCatalog,
  clearGaCatalog
} from "./knxImport";
import { clearSpotifyStore } from "./media/spotifyStore";
import {
  decryptHouseBackup,
  encryptHouseBackup,
  isEncryptedHouseBackup,
  rejectedBackupPassword,
  type EncryptedHouseBackup
} from "./houseBackupCrypto";
import { scheduleAdminProcessRestart } from "./processRestart";
import { releaseDoor } from "./intercoms";
import {
  effectiveIntercomReleaseMode,
  intercomSupportsRelease,
  isDoorbirdIntercom
} from "./intercomReleaseMode";
import type { MediaManager } from "./media/manager";
import type { LutronIntegrationManager } from "./lutron/manager";
import type { WsHub } from "./ws";
import { getConnectivitySnapshot } from "./startupConnectivity";
import { normalizeHouseCamerasRaw } from "./houseCameras";
import { normalizeHouseIntercomsRaw } from "./houseIntercoms";
import {
  applyPlaintextPasswords,
  applyKnxAlarmPin,
  assertUsersHaveHashes,
  assertUserLoginCredentials,
  mergePasswordHashes,
  mergeKnxAlarmPin,
  exclusiveAlarm,
  mergeLutronTelnetPasswords,
  validateHouseJson,
  validateFireplaceSemantics,
  validateIntercomSemantics,
  validateVoipSemantics,
  validateRgbwWwSemantics,
  validateLutronSemantics,
  validateLutronLoadOutputSemantics
} from "./houseValidate";
import { mergeVoipSecrets, normalizeVoip } from "./voip/normalize";
import { parseVoipHost, sipAdvertiseHost } from "./voip/host";
import { randomSipPassword } from "./voip/secrets";
import { asteriskProcessStatus } from "./voip/asteriskProcess";
import {
  resolveUserEndpoint,
  syncVoipFromConfig,
  testRingGroup,
  claimIntercomLine,
  intercomLinePhase,
  releaseIntercomLine,
  voipAmiUp,
  voipLogCall,
  voipRecentCalls,
  voipRegisteredExts
} from "./voip/manager";

function stripHash(u: User): User {
  // Keep the shape but blank out the hash. Clients should never see it.
  return { ...u, passwordHash: "", alarmPinHash: undefined };
}

/** Nonce → expiry timestamp (ms). Replaces the old Set + setTimeout pattern
 *  to avoid per-entry timer leaks and race conditions. */
const spotifyAuthStates = new Map<string, number>();
const SPOTIFY_STATE_TTL_MS = 10 * 60 * 1000;

/** Remove all expired nonces in one pass (lazy cleanup). */
function pruneSpotifyStates(): void {
  const now = Date.now();
  for (const [nonce, expiry] of spotifyAuthStates) {
    if (expiry <= now) spotifyAuthStates.delete(nonce);
  }
}

/** Per-intercom rate limit for the ring webhook: max 1 ring per 5 s. */
const lastRingWebhookTs = new Map<string, number>();
const RING_WEBHOOK_COOLDOWN_MS = 5_000;

/** APK-proxy: max 8 downloads / 10 min (home NUC, geen JWT). */
const apkDownloadTs: number[] = [];
const APK_WINDOW_MS = 10 * 60_000;
const APK_MAX = 8;

/** HTTP origin of the Flutter app (never 127.0.0.1 when the request came via LAN). */
function httpAppHome(req: { get(h: string): string | undefined }): string {
  const httpPort = process.env.PORT ?? "4000";
  const host = (req.get("host") ?? "").replace(/:\d+$/, "");
  if (host && !spotify.isLoopbackUrl(`http://${host}`)) {
    return `http://${host}:${httpPort}`;
  }
  const env = (process.env.PUBLIC_API_BASE ?? "").replace(/\/+$/, "");
  if (env && !spotify.isLoopbackUrl(env)) {
    try {
      const u = new URL(env.includes("://") ? env : `http://${env}`);
      if (u.hostname && !spotify.isLoopbackUrl(u.origin)) {
        return `http://${u.hostname}:${httpPort}`;
      }
    } catch {
      /* ignore */
    }
  }
  return `http://127.0.0.1:${httpPort}`;
}

/** Minimal HTML page shown in the browser after the Spotify redirect. */
function escapeHtml(s: string): string {
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function spotifyResultPage(
  message: string,
  home?: string,
  autoRedirect = false
): string {
  const safe = escapeHtml(message);
  const dest = (home ?? "").replace(/\/+$/, "");
  const refresh =
    autoRedirect && dest
      ? `<meta http-equiv="refresh" content="1;url=${dest}/">`
      : "";
  const back = dest
    ? `<p style="margin-top:1.25rem"><a href="${dest}/" style="color:#1db954">Terug naar de app</a></p>`
    : "";
  return `<!doctype html><html lang="nl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
${refresh}
<title>Spotify</title>
<style>body{font-family:system-ui,sans-serif;background:#121212;color:#fff;
display:flex;align-items:center;justify-content:center;height:100vh;margin:0;text-align:center}
.card{max-width:420px;padding:2rem}h1{font-size:1.25rem;margin:0 0 .75rem}
p{color:#b3b3b3;margin:0}a{color:#1db954}</style></head>
<body><div class="card"><h1>Spotify</h1><p>${safe}</p>${back}</div></body></html>`;
}

function lutronStatusPayload(lutron: LutronIntegrationManager) {
  const leap = lutron.getLeapStatus();
  const host = lutron.configuredHost(getConfig());
  return {
    connected: leap.connected,
    loggedIn: leap.connected,
    host: leap.host || host,
    port: 8081,
    protocol: "leap",
    paired: leap.paired,
    lastError: leap.lastError,
    clients: lutron.getStatus()
  };
}

/**
 * Strip sensitive bits before shipping config to a client and apply
 * per-user ACLs. Camera/intercom credentials never leave the backend.
 */
function publicConfig(cfg: HouseConfig, role: string, userId?: string) {
  const { users, cameras = [], intercoms = [], ...rest } = cfg;
  const me = users?.find((u) => u.id === userId);
  // Ship only the current user, with passwordHash stripped, so the client
  // can render an accurate capability UI.
  const mePublic = me
    ? [
        stripHash({
          ...me,
          role: normalizeRole(me.role),
          enabled: me.enabled !== false
        })
      ]
    : [];
  // The stripping below removes fields that the Device types mark as
  // required (rtsp/sources on camera/intercom) – intentional, since the
  // client never needs those – so we force the TS shape back to
  // HouseConfig after construction.
  const lutronSafe =
    rest.lutron != null
      ? {
          ...rest.lutron,
          ...(rest.lutron.telnet
            ? { telnet: { ...rest.lutron.telnet, password: "" } }
            : {}),
          ...(rest.lutron.leap
            ? {
                leap: {
                  paired: Boolean(
                    rest.lutron.leap.privateKey?.includes("PRIVATE KEY") &&
                      rest.lutron.leap.certificate?.includes("BEGIN CERTIFICATE")
                  )
                }
              }
            : {})
        }
      : undefined;

  const voipSafe = rest.voip
    ? {
        ...rest.voip,
        amiSecret: "",
        endpoints: (rest.voip.endpoints ?? []).map((e) => ({ ...e, password: "" }))
      }
    : undefined;

  const scrubbed = {
    ...rest,
    ...(lutronSafe ? { lutron: lutronSafe } : {}),
    ...(voipSafe ? { voip: voipSafe } : {}),
    users: mePublic,
    cameras: cameras.map((d) => {
      const { rtsp: _r, sources: _s, ...safe } = d.camera;
      return { ...d, camera: safe };
    }),
    intercoms: intercoms.map((d) => {
      const { rtsp: _r, sources: _s, ...restIc } = d.intercom;
      const doorbird = restIc.doorbird as
        | { password?: string; [k: string]: unknown }
        | undefined;
      const sip = restIc.sip as { password?: string; [k: string]: unknown } | undefined;
      const httpRelease = restIc.httpRelease as
        | { headers?: Record<string, string>; [k: string]: unknown }
        | undefined;
      const safeIntercom = {
        ...restIc,
        sipPassword: "",
        webhookPasscode: undefined,
        ...(doorbird && typeof doorbird === "object"
          ? { doorbird: { ...doorbird, password: "" } }
          : {}),
        ...(sip && typeof sip === "object" ? { sip: { ...sip, password: "" } } : {}),
        ...(httpRelease && typeof httpRelease === "object"
          ? { httpRelease: { ...httpRelease, headers: {} } }
          : {})
      } as typeof d.intercom;
      return { ...d, intercom: safeIntercom };
    }),
    floors: rest.floors.map((f) => ({
      ...f,
      rooms: f.rooms.map((room) => ({
        ...room,
        devices: room.devices.map((d) => {
          if (d.type === "lutron_homeworks") {
            const lh = d.lutronHomeworks;
            const tel = lh.telnet;
            if (!tel) return d;
            return {
              ...d,
              lutronHomeworks: {
                ...lh,
                telnet: { ...tel, password: "" }
              }
            };
          }
          return d;
        })
      }))
    }))
  } as unknown as HouseConfig;
  if (scrubbed.knxAlarm) {
    const set = Boolean(scrubbed.knxAlarm.pinHash);
    scrubbed.knxAlarm = { ...scrubbed.knxAlarm, pinHash: undefined, pinSet: set };
  }
  if (isStaffRole(role) || isStaffRole(me?.role) || !me?.access) return scrubbed;
  return filterConfigForUser(scrubbed, me);
}

/** House saves from the editor omit this key. Keep the installer toggle. */
function keepUpdateChannel(raw: unknown): void {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return;
  const body = raw as Record<string, unknown>;
  if (body.updateChannel === "beta" || body.updateChannel === "stable") return;
  const current = getConfig().updateChannel;
  if (current === "beta" || current === "stable") body.updateChannel = current;
}

/** Full house.json for the installer UI (no password hashes). */
function installerHouseForClient(cfg: HouseConfig): HouseConfig {
  const copy = structuredClone(cfg);
  if (copy.users) {
    for (const u of copy.users) {
      u.alarmPinSet = Boolean(u.alarmPinHash);
      u.passwordHash = "";
      u.alarmPinHash = undefined;
    }
  }
  walkDevices(copy, (d) => {
    if (d.type !== "lutron_homeworks") return;
    const tel = d.lutronHomeworks.telnet;
    if (tel && tel.password != null) tel.password = "";
  });
  const hlTel = copy.lutron?.telnet;
  if (hlTel && hlTel.password != null) hlTel.password = "";
  if (copy.voip) copy.voip.amiSecret = "";
  if (copy.knxAlarm) {
    const set = Boolean(copy.knxAlarm.pinHash);
    delete copy.knxAlarm.pinHash;
    copy.knxAlarm.pinSet = set;
  }
  return copy;
}

/** Parse an epoch-ms query param, falling back to `fallback`. */
function parseTs(raw: unknown, fallback: number): number {
  const n = Number(raw);
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : fallback;
}

/** Parse a positive integer query param clamped to [min, max]. */
function parseIntRange(
  raw: unknown,
  fallback: number,
  min: number,
  max: number
): number {
  const n = Number(raw);
  if (!Number.isFinite(n)) return fallback;
  return Math.min(max, Math.max(min, Math.floor(n)));
}

/** Cloud metadata, loopback and the rest of the LAN stay closed. */
function isBlockedArtHost(parsed: URL): boolean {
  const host = parsed.hostname.toLowerCase().replace(/^\[|\]$/g, "");
  if (
    host === "localhost" ||
    host.endsWith(".local") ||
    host === "::1" ||
    host === "0:0:0:0:0:0:0:1"
  ) {
    return true;
  }
  // IPv6-mapped IPv4 loopback / RFC1918
  if (host.startsWith("::ffff:")) {
    return isBlockedArtHost(new URL(parsed.href.replace(parsed.hostname, host.slice(7))));
  }
  return (
    /^(127\.|10\.|0\.|192\.168\.|169\.254\.)/.test(host) ||
    /^172\.(1[6-9]|2\d|3[01])\./.test(host) ||
    /^(fc|fd)/i.test(host) ||
    host.includes(":") // overige IPv6 privé/link-local → blokkeer; allowlist via device-match
  );
}

/** Sonos and BluOS serve cover art from the player on the LAN — alleen bij device-match. */
function isPlayerArtworkUrl(parsed: URL): boolean {
  const port = parsed.port || (parsed.protocol === "https:" ? "443" : "80");
  const path = parsed.pathname;
  const host = parsed.hostname.toLowerCase().replace(/^\[|\]$/g, "");
  let allowed = false;
  walkDevices(getConfig(), (d) => {
    if (allowed) return;
    if (d.type === "media_sonos") {
      const h = d.sonos.host?.trim().toLowerCase();
      const p = String(d.sonos.port ?? 1400);
      if (h && h === host && p === port && /^\/getaa$/i.test(path)) allowed = true;
    }
    if (d.type === "media_bluesound") {
      const h = d.bluesound.host?.trim().toLowerCase();
      const p = String(d.bluesound.port ?? 11000);
      if (h && h === host && p === port && /art|image|cover/i.test(path)) {
        allowed = true;
      }
    }
    if (d.type === "media_heos") {
      // HEOS artwork is usually HTTPS CDN; allow configured speaker host too.
      const h = d.heos.host?.trim().toLowerCase();
      if (h && h === host) allowed = true;
    }
  });
  // HEOS album art is often on Denon/HEOS CDN hosts (https).
  if (
    !allowed &&
    (host.endsWith(".heos.com") ||
      host.endsWith(".heosbydenon.com") ||
      host.endsWith(".denon.com") ||
      host.endsWith(".marantz.com"))
  ) {
    allowed = true;
  }
  return allowed;
}

/** Sonos/TuneIn sometimes omit or mangle Content-Type; sniff magic bytes. */
function sniffImageContentType(
  buf: ArrayBuffer,
  declared: string
): string | null {
  const ct = declared.split(";")[0]?.trim().toLowerCase() ?? "";
  if (ct.startsWith("image/")) return ct;
  const u = new Uint8Array(buf);
  if (u.length >= 3 && u[0] === 0xff && u[1] === 0xd8 && u[2] === 0xff) {
    return "image/jpeg";
  }
  if (
    u.length >= 8 &&
    u[0] === 0x89 &&
    u[1] === 0x50 &&
    u[2] === 0x4e &&
    u[3] === 0x47
  ) {
    return "image/png";
  }
  if (
    u.length >= 12 &&
    u[0] === 0x52 &&
    u[1] === 0x49 &&
    u[2] === 0x46 &&
    u[3] === 0x46 &&
    u[8] === 0x57 &&
    u[9] === 0x45 &&
    u[10] === 0x42 &&
    u[11] === 0x50
  ) {
    return "image/webp";
  }
  if (u.length >= 6 && u[0] === 0x47 && u[1] === 0x49 && u[2] === 0x46) {
    return "image/gif";
  }
  return null;
}

export function buildRouter(
  bus: KnxBus,
  ws: WsHub,
  scheduler: SchedulerHandle,
  media: MediaManager,
  lutron: LutronIntegrationManager,
  logStore: LogStore,
  logSampler: LogSamplerHandle
) {
  const r = Router();
  attachKnxSceneLearn(bus, (p) => ws.broadcastSceneHeard(p));

  /** Public: running version + optional newer GitHub release/tag. */
  r.get("/version", async (req, res) => {
    const force = req.query.refresh === "1" || req.query.refresh === "true";
    const cfg = getConfig();
    const updateChannel = normalizeUpdateChannel(cfg.updateChannel);
    const latest = await getGithubLatest(force, updateChannel);
    const updateAvailable = isUpdateAvailableOnGithub(latest);
    const serverUpdate = readServerUpdateStatus();
    const apk = latest?.androidApk ?? null;
    const apkVersion = apk
      ? cachedApkVersionLabel(apk.id, apk.sizeBytes)
      : null;
    res.json({
      version: appVersionInfo.version,
      semver: appVersionInfo.semver,
      build: appVersionInfo.build,
      autoUpdate: cfg.autoUpdate !== false,
      githubRepo: process.env.GITHUB_REPO?.trim() || "Archie-Automation/visualisatie",
      updateChannel,
      latest: latest
        ? {
            version: latest.version,
            semver: latest.semver,
            build: latest.build,
            tag: latest.tag,
            htmlUrl: latest.htmlUrl,
            source: latest.source,
            checkedAt: latest.checkedAt,
            androidApk: apk
              ? {
                  available: apkVersion != null,
                  name: `archie-os-${apk.id}.apk`,
                  sizeBytes: apk.sizeBytes,
                  downloadPath: "/api/app/android.apk",
                  version: apkVersion
                }
              : null
          }
        : null,
      updateAvailable,
      serverUpdate: {
        agentReady: serverUpdate.agentReady,
        state: serverUpdate.state,
        message: serverUpdate.message,
        error: serverUpdate.error
      }
    });
    warmAndroidApk(updateChannel);
  });

  /**
   * Stream the latest Android APK.
   * Cache on disk after the first GitHub fetch so tablets hit the NUC, not
   * GitHub. Geen JWT (rate-limit). No refresh=1 wait before headers — that
   * closed the Android client before a status line arrived.
   */
  r.get("/app/android.apk", async (req, res) => {
    const now = Date.now();
    while (apkDownloadTs.length > 0 && now - apkDownloadTs[0]! > APK_WINDOW_MS) {
      apkDownloadTs.shift();
    }
    if (apkDownloadTs.length >= APK_MAX) {
      return res.status(429).json({ error: "too many apk downloads" });
    }
    apkDownloadTs.push(now);

    req.setTimeout(10 * 60 * 1000);
    res.setTimeout(10 * 60 * 1000);

    try {
      const updateChannel = normalizeUpdateChannel(getConfig().updateChannel);
      await sendAndroidApk(res, updateChannel);
    } catch (err) {
      logger.warn({ err }, "APK-download naar tablet mislukt");
      if (!res.headersSent) {
        res.status(502).json({ error: "apk_download_failed" });
      } else if (!res.writableEnded) {
        res.destroy();
      }
    }
  });

  r.get("/health", (req, res) => {
    const pub = { ok: true, serverId: serverId(), remoteUrl: remoteUrl() };
    // Zonder login geen KNX-adres, medianamen of VoIP-status.
    const tok = peekToken(req);
    if (!tok) return res.json(pub);
    const connectivity = getConnectivitySnapshot(bus, media, lutron);
    const warnings: string[] = [];
    if (!connectivity.knx.disabled && !connectivity.knx.simulate && !connectivity.knx.connected) {
      warnings.push(
        `KNX not connected to ${connectivity.knx.host}:${connectivity.knx.port}`
      );
    }
    for (const m of connectivity.media) {
      if (!m.online) {
        warnings.push(`Media offline: ${m.brand} (${m.name})`);
      }
    }
    for (const l of connectivity.lutron) {
      if (!l.connected) {
        warnings.push(`Lutron telnet offline: ${l.name} (${l.host}:${l.port})`);
      }
    }
    const cfgNow = getConfig();
    const pbx = asteriskProcessStatus();
    const regs = new Set(voipRegisteredExts());
    const sipDoors = (cfgNow.intercoms ?? []).filter(
      (ic) => ic.intercom.sipExt && ic.intercom.sipPassword
    );
    res.json({
      ok: true,
      // App-routewissel: herken dezelfde NUC via LAN én via de cloud-URL.
      serverId: serverId(),
      remoteUrl: remoteUrl(),
      warnings,
      connectivity,
      voip: {
        enabled: cfgNow.voip?.enabled === true,
        amiUp: voipAmiUp(),
        pbxRunning: pbx.running,
        pbxRestarts: pbx.restarts,
        pbxLastExit: pbx.lastExit,
        pbxLastError: pbx.lastError,
        doorsRegistered: sipDoors.filter((ic) => regs.has(ic.intercom.sipExt!)).length,
        doors: sipDoors.length,
        phonesRegistered: (cfgNow.voip?.endpoints ?? []).filter((e) => regs.has(e.ext)).length,
        phones: (cfgNow.voip?.endpoints ?? []).length,
        calls: voipRecentCalls(),
        // Alleen bij een kapotte PBX: startfout zonder login te kunnen lezen.
        pbxLog: pbx.running ? [] : pbx.recent.slice(-8)
      },
      mustChangePassword: factoryPasswordActive(
        (cfgNow.users ?? []).find((u) => u.id === tok.sub)?.passwordHash
      )
    });
  });

  /** ICE-servers voor WebRTC (camera + intercom). TURN-credentials zijn
   *  per gebruiker en tijdelijk; zonder TURN_HOST alleen STUN. */
  r.get("/media/ice", requireAuth, (req: AuthedRequest, res) => {
    res.setHeader("cache-control", "no-store");
    res.json(iceBundleFor(req.user?.username ?? "app"));
  });

  /** Proxy for Sonos/Spotify album art.
   *  Image.network kan geen JWT meesturen, dus geen requireAuth.
   *  SSRF: privé-adressen blijven dicht, behalve Sonos/BluOS-artwork op de speler. */
  r.get("/media-art", async (req, res) => {
    const fail = (status: number, body: string) => {
      // Sonos /getaa 404s while a playlist is still loading, then serves the
      // cover at the same URL. A cached error keeps the player on the
      // placeholder until the screen is opened again.
      res.setHeader("Cache-Control", "no-store");
      return res.status(status).send(body);
    };
    const u = req.query["u"];
    if (typeof u !== "string" || !u.startsWith("http")) {
      return fail(400, "bad url");
    }
    let current = u;
    for (let hop = 0; hop < 3; hop++) {
      let parsed: URL;
      try {
        parsed = new URL(current);
      } catch {
        return fail(400, "bad url");
      }
      if (isBlockedArtHost(parsed) && !isPlayerArtworkUrl(parsed)) {
        return fail(403, "private address blocked");
      }
      try {
        const upstream = await fetch(current, {
          redirect: "manual",
          signal: AbortSignal.timeout(4000),
          headers: { "User-Agent": "Linux UPnP/1.0 Sonos/80.0-00000" }
        });
        if (upstream.status >= 300 && upstream.status < 400) {
          const loc = upstream.headers.get("location");
          if (!loc) return fail(404, "not found");
          current = new URL(loc, current).toString();
          continue;
        }
        if (!upstream.ok) {
          return fail(404, "not found");
        }
        const ct = upstream.headers.get("content-type") ?? "";
        const buf = await upstream.arrayBuffer();
        if (buf.byteLength === 0 || buf.byteLength > 2_000_000) {
          return fail(404, "no image");
        }
        const sniffed = sniffImageContentType(buf, ct);
        if (!sniffed) {
          return fail(404, "no image");
        }
        res.setHeader("Content-Type", sniffed);
        const isSonosGetaa = /\/getaa(?:\?|$)/i.test(current);
        res.setHeader(
          "Cache-Control",
          isSonosGetaa ? "no-cache" : "public, max-age=3600"
        );
        res.send(Buffer.from(buf));
        return;
      } catch {
        return fail(502, "upstream error");
      }
    }
    return fail(404, "not found");
  });

  // ── Satel integration config (enabled + partitions + arm_modes) ─────────
  // GET  /api/satel-config  → { enabled, partitions: [{number, name, arm_modes?}] }
  // POST /api/satel-config  → body { enabled?, partitions? }, responds 204
  r.get("/satel-config", requireAuth, (req: AuthedRequest, res) => {
    const cfg = getConfig();
    const enabled = cfg.satel?.enabled ?? false;
    const u = currentUser(req);
    const allowed =
      isStaffRole(req.user?.role) ||
      isStaffRole(u?.role) ||
      houseFunctionAllowed(u?.access, "alarm");
    res.json({
      enabled: Boolean(enabled && allowed),
      partitions: allowed ? (cfg.satel?.partitions ?? []) : []
    });
  });

  r.post("/satel-config", requireAuth, requireInstaller, (req: AuthedRequest, res) => {
    const { enabled, partitions } = req.body ?? {};
    updateConfig((draft) => {
      draft.satel = draft.satel ?? {};
      if (enabled !== undefined) draft.satel.enabled = Boolean(enabled);
      if (enabled === true && draft.knxAlarm) draft.knxAlarm.enabled = false;
      if (Array.isArray(partitions)) {
        draft.satel.partitions = (
          partitions as Array<{
            number: unknown;
            name: unknown;
            arm_modes?: unknown;
          }>
        )
          .filter((p) => typeof p.number === "number" && typeof p.name === "string")
          .map((p) => {
            const row = p as {
              number: unknown;
              name: unknown;
              arm_modes?: unknown;
              building_ids?: unknown;
              visible?: unknown;
              follow_partition?: unknown;
              followPartition?: unknown;
            };
            const out: {
              number: number;
              name: string;
              arm_modes?: Array<{
                mode: number;
                name: string;
                quiet_exit?: boolean;
              }>;
              building_ids?: string[];
              visible?: boolean;
              follow_partition?: number;
            } = {
              number: row.number as number,
              name: row.name as string
            };
            if (Array.isArray(row.arm_modes)) {
              const modes = (
                row.arm_modes as Array<{
                  mode?: unknown;
                  name?: unknown;
                  quiet_exit?: unknown;
                }>
              )
                .filter(
                  (m) =>
                    typeof m.mode === "number" &&
                    m.mode >= 0 &&
                    m.mode <= 3 &&
                    typeof m.name === "string" &&
                    (m.name as string).trim().length > 0
                )
                .map((m) => ({
                  mode: m.mode as number,
                  name: (m.name as string).trim(),
                  quiet_exit: m.quiet_exit === true
                }));
              if (modes.length > 0) out.arm_modes = modes;
            }
            if (Array.isArray(row.building_ids)) {
              const ids = row.building_ids
                .map((id) => String(id ?? "").trim())
                .filter((id) => id.length > 0);
              if (ids.length > 0) out.building_ids = ids;
            }
            if (row.visible === false) out.visible = false;
            const followRaw = row.follow_partition ?? row.followPartition;
            const follow =
              typeof followRaw === "number"
                ? followRaw
                : typeof followRaw === "string"
                  ? Number(followRaw)
                  : NaN;
            if (Number.isInteger(follow) && follow >= 1 && follow <= 32) {
              out.follow_partition = follow;
            }
            return out;
          });
      }
    });
    // Tablets/Android horen de AAN-tegel pas na config_changed.
    ws.broadcastConfigChanged(getConfigVersion());
    return res.status(204).end();
  });

  function alarmAllowed(req: AuthedRequest): boolean {
    const u = currentUser(req);
    return (
      isStaffRole(req.user?.role) ||
      isStaffRole(u?.role) ||
      houseFunctionAllowed(u?.access, "alarm")
    );
  }

  r.all("/satel/:op", requireAuth, (req: AuthedRequest, res) => {
    const op = req.params.op;
    const level = satelOpLevel(req.method, op);
    if (!level) {
      res.status(404).json({ detail: "Onbekende alarmopdracht." });
      return;
    }
    const ok = level === "installer" ? isInstallerRole(req.user?.role) : alarmAllowed(req);
    if (!ok) {
      res.status(403).json({ detail: "Geen toegang tot het alarm." });
      return;
    }
    void proxySatel(req, res, op);
  });

  /** Naam van het ingelogde account, voor de begroeting na uitschakelen met de huiscode. */
  function accountName(req: AuthedRequest): string | undefined {
    const u = currentUser(req);
    return u?.displayName?.trim() || u?.username || req.user?.username || undefined;
  }

  r.get("/knx-alarm", requireAuth, (req: AuthedRequest, res) => {
    if (!alarmAllowed(req)) {
      res.json({ ...knxAlarmStatus(), enabled: false, sensors: [] });
      return;
    }
    res.json(knxAlarmStatus());
  });

  r.post("/knx-alarm/arm", requireAuth, async (req: AuthedRequest, res) => {
    if (!alarmAllowed(req)) {
      res.status(403).json({ error: "forbidden", message: "Geen alarmrechten." });
      return;
    }
    const mode = (req.body as { mode?: unknown })?.mode;
    const pin = (req.body as { pin?: unknown })?.pin;
    if (mode !== "aanwezig" && mode !== "afwezig") {
      res.status(400).json({ error: "bad_mode", message: "Kies aanwezig of afwezig." });
      return;
    }
    if (typeof pin !== "string") {
      res.status(400).json({ error: "bad_pin", message: "Code ontbreekt." });
      return;
    }
    const result = await knxAlarmArm(mode, pin);
    if (!result.ok) {
      res.status(result.statusCode).json({ error: result.error, message: result.message });
      return;
    }
    res.json(result.status);
  });

  r.post("/knx-alarm/disarm", requireAuth, async (req: AuthedRequest, res) => {
    if (!alarmAllowed(req)) {
      res.status(403).json({ error: "forbidden", message: "Geen alarmrechten." });
      return;
    }
    const pin = (req.body as { pin?: unknown })?.pin;
    if (typeof pin !== "string") {
      res.status(400).json({ error: "bad_pin", message: "Code ontbreekt." });
      return;
    }
    const result = await knxAlarmDisarm(pin);
    if (!result.ok) {
      res.status(result.statusCode).json({ error: result.error, message: result.message });
      return;
    }
    res.json({ ...result.status, by: result.by ?? accountName(req) });
  });

  r.post("/knx-alarm/bypass", requireAuth, async (req: AuthedRequest, res) => {
    if (!alarmAllowed(req)) {
      res.status(403).json({ error: "forbidden", message: "Geen alarmrechten." });
      return;
    }
    const body = (req.body ?? {}) as { id?: unknown; bypass?: unknown; pin?: unknown };
    if (typeof body.id !== "string" || typeof body.bypass !== "boolean") {
      res.status(400).json({ error: "bad_args", message: "Sensor en overbruggen ontbreken." });
      return;
    }
    const result = await knxAlarmBypass(
      body.id,
      body.bypass,
      typeof body.pin === "string" ? body.pin : ""
    );
    if (!result.ok) {
      res.status(result.statusCode).json({ error: result.error, message: result.message });
      return;
    }
    res.json(result.status);
  });

  r.post("/auth/login", async (req, res) => {
    const { username, password } = req.body ?? {};
    if (!username || !password)
      return res.status(400).json({ error: "username & password required" });
    const peer = String(req.socket.remoteAddress ?? "unknown");
    const userKey = String(username);
    if (!loginAllowed(peer, userKey)) {
      return res.status(429).json({ error: "te veel pogingen, wacht even" });
    }
    const result = await authenticate(username, password, { remote: isRemoteFacing(req) });
    if (!result) {
      loginFailed(peer, userKey);
      return res.status(401).json({ error: "invalid credentials" });
    }
    loginSucceeded(peer, userKey);
    // Naast het lange login-token ook een refresh-token, zodat de app stil kan
    // vernieuwen en per apparaat ingetrokken kan worden.
    const device = String(req.body?.device ?? req.get("user-agent") ?? "app").slice(0, 64);
    const kind = parseSessionKind(req.body?.kind);
    const session = issueSessionForUser(
      result.user.id,
      device,
      invitedGateId(req) ?? undefined,
      kind
    );
    if (!session) return res.status(500).json({ error: "session" });
    // Het token is aan dit apparaat gebonden. Afmelden maakt het meteen ongeldig.
    writeSessionCookie(req, res, session.accessToken);
    res.json({
      ...result,
      token: session.accessToken,
      refreshToken: session.refreshToken,
      sessionId: session.sessionId,
      kind: sessionKindOf(session.sessionId)
    });
  });

  /**
   * Wachtwoord kwijt: alleen een commando op de NUC (127.0.0.1).
   * Het huis-LAN en het cloud-adres krijgen hier geen antwoord.
   */
  r.post("/auth/local-password", async (req, res) => {
    if (!isLoopbackAddress(req.socket.remoteAddress)) {
      return res.status(404).json({ error: "niet gevonden" });
    }
    const username = String(req.body?.username ?? "").trim();
    const password = typeof req.body?.password === "string" ? req.body.password : "";
    const me = (getConfig().users ?? []).find((u) => u.username === username);
    if (!me) return res.status(404).json({ error: "onbekend account" });
    const result = await setOwnPassword(me.id, password);
    if (!result.ok) return res.status(400).json({ error: result.error });
    revokeAllForUser(me.id);
    res.json({ ok: true });
  });

  /** Eerste login: vervangt het fabriekswachtwoord. Daarna werkt admin/admin niet meer. */
  r.post("/auth/password", requireAuth, async (req: AuthedRequest, res) => {
    const password = typeof req.body?.password === "string" ? req.body.password : "";
    const keep = req.user?.sid ?? null;
    const result = await setOwnPasswordAndRevoke(req.user!.sub, password, keep);
    if (!result.ok) return res.status(400).json({ error: result.error });
    res.json({ ok: true, mustChangePassword: false });
  });

  /* ------------------------- Koppelen (QR) en refresh ------------------ */

  /**
   * Uitnodiging maken voor een bestaande gebruiker.
   * Alleen staff (eigenaar/installer), ook vanaf een wandpaneel.
   * `transfer` = zelfde browser → cloud (geen tweede apparaat).
   */
  r.post("/auth/pair/start", requireAuth, (req: AuthedRequest, res) => {
    const me = req.user!;
    const transfer = req.body?.transfer === true;
    const wanted = typeof req.body?.userId === "string" ? req.body.userId.trim() : "";
    let userId = me.sub;
    let transferSid: string | undefined;

    if (transfer) {
      // Zelfde login meenemen naar het cloudadres. Geen tweede apparaat.
      if (!me.sid || !sessionLive(me.sid)) {
        return res.status(401).json({ error: "session revoked" });
      }
      transferSid = me.sid;
    } else {
      // Alleen eigenaar/installer — ook vanaf een wandpaneel. Gewone users
      // (en dus een openbaar paneel zonder staff-login) kunnen dit niet.
      if (!isStaffRole(me.role)) {
        return res.status(403).json({
          error: "staff only",
          message: "Alleen de eigenaar of installer mag iemand uitnodigen."
        });
      }
      if (!wanted) {
        return res.status(400).json({
          error: "user_required",
          message: "Kies eerst een gebruiker (Gebruikers → Uitnodigen)."
        });
      }
      const target = (getConfig().users ?? []).find((u) => u.id === wanted);
      if (!target) return res.status(404).json({ error: "unknown user" });
      // Superuser mag geen installer-uitnodiging minten.
      if (
        normalizeRole(me.role) === "superuser" &&
        isInstallerRole(target.role)
      ) {
        return res.status(403).json({
          error: "forbidden",
          message: "Super user mag geen installer uitnodigen."
        });
      }
      userId = wanted;
    }

    const { code, expiresAt, gateTicket } = createPairCode(userId, me.username, transferSid);
    const localUrl = clientApiBase(req);
    const remote = remoteUrl();
    const base = remote ?? localUrl;
    const qs = new URLSearchParams({ code, local: localUrl });
    if (remote) {
      qs.set("remote", remote);
      // Opent het cloud-adres in deze browser. Zonder ticket blijft de pagina dicht.
      qs.set("ticket", gateTicket);
    }
    res.setHeader("cache-control", "no-store");
    res.json({
      code,
      expiresAt,
      localUrl,
      remoteUrl: remote,
      serverId: serverId(),
      // Pad-URL: op een telefoon met de app geïnstalleerd opent Android/iOS
      // (App Links) de app direct; in een browser stuurt index.ts door naar
      // de hash-route `/#/pair?...` van de web-app.
      qr: `${base}/pair?${qs.toString()}`
    });
  });

  const pairFails = new Map<string, { n: number; until: number; first: number }>();
  r.post("/auth/pair/claim", (req, res) => {
    const ip = req.ip ?? "?";
    const now = Date.now();
    const f = pairFails.get(ip) ?? { n: 0, until: 0, first: now };
    if (f.until > now) return res.status(429).json({ error: "te veel pogingen" });
    const code = String(req.body?.code ?? "");
    const device = String(req.body?.device ?? req.get("user-agent") ?? "telefoon").slice(0, 64);
    const kind = parseSessionKind(req.body?.kind);
    const issued = claimPairCode(code, device, invitedGateId(req) ?? undefined, kind);
    if (!issued) {
      if (now - f.first > 60_000) {
        f.n = 0;
        f.first = now;
      }
      f.n += 1;
      if (f.n >= 5) f.until = now + 10 * 60_000;
      pairFails.set(ip, f);
      return res.status(400).json({ error: "code ongeldig of verlopen" });
    }
    pairFails.delete(ip);
    res.setHeader("cache-control", "no-store");
    writeSessionCookie(req, res, issued.accessToken);
    res.json({
      token: issued.accessToken,
      refreshToken: issued.refreshToken,
      sessionId: issued.sessionId,
      kind: sessionKindOf(issued.sessionId),
      user: issued.user,
      localUrl: clientApiBase(req),
      remoteUrl: remoteUrl(),
      serverId: serverId()
    });
  });

  /** Dit apparaat markeren als wandpaneel (of terug naar telefoon/web). */
  r.put("/auth/sessions/me/kind", requireAuth, (req: AuthedRequest, res) => {
    const me = req.user!;
    if (!me.sid || !sessionLive(me.sid)) {
      return res.status(401).json({ error: "session revoked" });
    }
    const kind = parseSessionKind(req.body?.kind);
    if (!kind) {
      return res.status(400).json({ error: "kind must be phone, panel or web" });
    }
    // Paneel uit zetten mag alleen staff — anders zet een bezoeker het weer open.
    if (kind !== "panel" && !isStaffRole(me.role)) {
      return res.status(403).json({
        error: "staff only",
        message: "Alleen de eigenaar of installer kan wandpaneel-modus uitzetten."
      });
    }
    if (!setSessionKind(me.sid, kind)) {
      return res.status(404).json({ error: "session not found" });
    }
    res.setHeader("cache-control", "no-store");
    res.json({ ok: true, kind: sessionKindOf(me.sid) });
  });

  r.get("/auth/sessions/me", requireAuth, (req: AuthedRequest, res) => {
    const sid = req.user?.sid;
    if (!sid || !sessionLive(sid)) {
      return res.status(401).json({ error: "session revoked" });
    }
    const mine = listSessions(req.user!.sub).find((s) => s.id === sid);
    if (!mine) return res.status(404).json({ error: "session not found" });
    res.setHeader("cache-control", "no-store");
    res.json({
      session: {
        ...mine,
        kind: mine.kind ?? sessionKindOf(sid)
      }
    });
  });

  r.post("/auth/refresh", (req, res) => {
    const out = refreshAccess(
      String(req.body?.refreshToken ?? ""),
      typeof req.body?.device === "string" ? req.body.device : undefined
    );
    if (!out) return res.status(401).json({ error: "refresh invalid" });
    res.setHeader("cache-control", "no-store");
    writeSessionCookie(req, res, out.accessToken);
    res.json({
      token: out.accessToken,
      refreshToken: out.refreshToken,
      user: out.user,
      sessionId: out.sessionId
    });
  });

  r.post("/auth/logout", (req, res) => {
    const rt = String(req.body?.refreshToken ?? "");
    writeSessionCookie(req, res, null);
    res.json({ ok: rt ? revokeRefreshToken(rt) : false });
  });

  /** Gekoppelde apparaten: eigen lijst; staff ziet alles of één gebruiker (`?userId=`). */
  r.get("/auth/sessions", requireAuth, (req: AuthedRequest, res) => {
    const staff = isStaffRole(req.user?.role);
    const wanted = typeof req.query["userId"] === "string" ? String(req.query["userId"]) : "";
    let scope: string | null = req.user!.sub;
    if (staff && req.query["all"] === "1") scope = null;
    else if (staff && wanted) scope = wanted;
    res.setHeader("cache-control", "no-store");
    res.json({ sessions: listSessions(scope) });
  });

  r.delete("/auth/sessions/:id", requireAuth, (req: AuthedRequest, res) => {
    const staff = isStaffRole(req.user?.role);
    const ok = revokeSession(req.params.id, staff ? null : req.user!.sub);
    res.status(ok ? 200 : 404).json({ ok });
  });

  /* ------------------------- Push (deurbel bij gesloten app) ----------- */

  /** Firebase-clientconfig + of push op deze server actief is. */
  r.get("/push/config", requireAuth, async (_req, res) => {
    res.setHeader("cache-control", "no-store");
    const firebase = await pushClientConfig();
    res.json({ enabled: pushEnabled() && firebase != null, firebase });
  });

  r.post("/push/register", requireAuth, (req: AuthedRequest, res) => {
    const token = typeof req.body?.token === "string" ? req.body.token.trim() : "";
    const platform = req.body?.platform === "ios" ? "ios" : req.body?.platform === "android" ? "android" : null;
    if (!token || token.length < 20 || token.length > 4096 || !platform) {
      return res.status(400).json({ error: "token en platform (android|ios) vereist" });
    }
    const sessionId = typeof req.body?.sessionId === "string" && req.body.sessionId ? req.body.sessionId : undefined;
    registerToken({ token, platform, userId: req.user!.sub, sessionId });
    res.json({ ok: true });
  });

  r.delete("/push/register", requireAuth, (req: AuthedRequest, res) => {
    const token = typeof req.body?.token === "string" ? req.body.token.trim() : "";
    if (!token) return res.status(400).json({ error: "token vereist" });
    res.json({ ok: unregisterToken(token, req.user!.sub) });
  });

  /** Testbel vanaf de telefoon zelf (Instellingen): alleen naar de eigen gebruiker. */
  r.post("/push/test", requireAuth, (req: AuthedRequest, res) => {
    if (!pushEnabled()) return res.status(409).json({ error: "push niet actief (geen Archie Cloud)" });
    const ic = collectIntercoms(getConfig())[0];
    pushRing({
      intercomId: ic?.id ?? "test",
      name: ic?.name ?? "Testbel",
      ts: Date.now(),
      userIds: new Set([req.user!.sub])
    });
    res.json({ ok: true });
  });

  r.get("/users", requireAuth, requireStaff, (_req, res) => {
    const users = (getConfig().users ?? []).map((u) =>
      stripHash({
        ...u,
        role: normalizeRole(u.role),
        enabled: u.enabled !== false
      })
    );
    res.json({ users });
  });

  r.put("/users", requireAuth, requireStaff, async (req: AuthedRequest, res) => {
    const actor = currentUser(req);
    if (!actor) return res.status(403).json({ error: "onbekende gebruiker" });

    const StarOrIds = z.union([z.literal("*"), z.array(z.string())]);
    const parsed = z
      .object({
        users: z.array(
          z.object({
            id: z.string().min(1),
            username: z.string().min(1),
            displayName: z.string().optional(),
            role: z.enum(["installer", "superuser", "user", "admin"]),
            passwordHash: z.string().optional(),
            password: z.string().optional(),
            enabled: z.boolean().optional(),
            access: z
              .object({
                floors: StarOrIds.optional(),
                rooms: StarOrIds.optional(),
                functions: StarOrIds.optional(),
                roomFunctions: z.record(StarOrIds).optional(),
                devices: StarOrIds.optional(),
                scenes: StarOrIds.optional(),
                canRelease: StarOrIds.optional(),
                talkIntercoms: StarOrIds.optional(),
                editScenes: z.boolean().optional()
              })
              .optional()
          })
        )
      })
      .safeParse(req.body);
    if (!parsed.success) {
      return res
        .status(400)
        .json({ error: "ongeldige gebruikerslijst", details: parsed.error.issues });
    }

    const previous = getConfig();
    const credErr = assertUserLoginCredentials(
      parsed.data.users,
      previous.users ?? []
    );
    if (credErr) return res.status(400).json({ error: credErr });

    const body = { users: parsed.data.users as unknown as User[] };
    await applyPlaintextPasswords(body);
    await applyKnxAlarmPin(body);

    const prevById = new Map((previous.users ?? []).map((u) => [u.id, u]));
    const nextUsers = body.users.map((u) => {
      const c = canonicalizeStoredUser({
        ...u,
        passwordHash: u.passwordHash ?? ""
      });
      const prev = prevById.get(c.id);
      if (prev?.doorbellMutedUntil && c.doorbellMutedUntil == null) {
        c.doorbellMutedUntil = prev.doorbellMutedUntil;
      }
      return c;
    });
    const draft = structuredClone(previous);
    draft.users = nextUsers;
    mergePasswordHashes(draft, previous);
    const userErr = assertUsersHaveHashes(draft);
    if (userErr) return res.status(400).json({ error: userErr });

    const mutErr = assertUsersMutation(
      actor,
      previous.users ?? [],
      draft.users ?? []
    );
    if (mutErr) return res.status(403).json({ error: mutErr });

    persistConfig(draft);
    ws.broadcastConfigChanged(getConfigVersion());

    // Apparaten afmelden van wie een nieuw wachtwoord kreeg, uitgezet of
    // verwijderd is. Het apparaat waarmee de wijziging gedaan wordt blijft
    // staan als het om het eigen wachtwoord gaat (`keepSessionId`).
    const keep = typeof req.body?.keepSessionId === "string" ? req.body.keepSessionId : null;
    const nextById = new Map((draft.users ?? []).map((u) => [u.id, u]));
    const changedPw = new Set(
      parsed.data.users.filter((u) => typeof u.password === "string" && u.password.length > 0).map((u) => u.id)
    );
    for (const prev of previous.users ?? []) {
      const next = nextById.get(prev.id);
      const removed = !next;
      const disabled = !!next && next.enabled === false && prev.enabled !== false;
      const hashChanged = !!next && !!prev.passwordHash && next.passwordHash !== prev.passwordHash;
      const roleChanged =
        !!next && normalizeRole(next.role) !== normalizeRole(prev.role);
      if (
        !removed &&
        !disabled &&
        !hashChanged &&
        !roleChanged &&
        !changedPw.has(prev.id)
      ) {
        continue;
      }
      const n = revokeAllForUser(prev.id, prev.id === actor.id && !removed ? keep : null);
      if (n > 0) {
        logger.info(
          { user: prev.username, n, removed, disabled, roleChanged },
          "sessies ingetrokken"
        );
      }
    }

    const users = (getConfig().users ?? []).map((u) =>
      stripHash({
        ...u,
        role: normalizeRole(u.role),
        enabled: u.enabled !== false
      })
    );
    res.json({ ok: true, users });
  });

  r.patch(
    "/me/doorbell-mute",
    requireAuth,
    (req: AuthedRequest, res) => {
      const parsed = z
        .object({
          until: z.union([z.string().min(10).max(48), z.null()])
        })
        .safeParse(req.body);
      if (!parsed.success) {
        return res.status(400).json({ error: "ongeldige stil-tot tijd" });
      }
      const actor = currentUser(req);
      if (!actor) return res.status(403).json({ error: "onbekende gebruiker" });
      const until = parsed.data.until;
      if (until != null && Number.isNaN(Date.parse(until))) {
        return res.status(400).json({ error: "ongeldige stil-tot tijd" });
      }
      updateConfig((draft) => {
        const u = (draft.users ?? []).find((x) => x.id === actor.id);
        if (!u) return;
        if (until == null || until.trim() === "") {
          delete u.doorbellMutedUntil;
        } else {
          u.doorbellMutedUntil = until;
        }
      });
      ws.broadcastConfigChanged(getConfigVersion());
      const live = currentUser(req);
      res.json({
        ok: true,
        doorbellMutedUntil: live?.doorbellMutedUntil ?? null
      });
    }
  );

  r.get("/config", requireAuth, (req: AuthedRequest, res) => {
    const cfg = getConfig();
    res.json(publicConfig(cfg, req.user!.role, req.user!.sub));
  });

  /**
   * Wandtablet: buitentemperatuur-GA voor screensaver. Lokaal op het paneel
   * is niet genoeg — de NUC moet de GA abonneren (DPT 9.001) anders blijft
   * de screensaver zonder waarde (alleen klok).
   */
  r.put("/display-panel/outdoor-temperature", requireAuth, requireStaff, async (req, res) => {
    const body = z
      .object({
        enabled: z.boolean(),
        temperatureGa: z.string().optional()
      })
      .safeParse(req.body);
    if (!body.success) {
      res.status(400).json({ error: "ongeldige payload" });
      return;
    }
    const ga = (body.data.temperatureGa ?? "").trim();
    if (body.data.enabled && !/^\d+\/\d+\/\d+$/.test(ga)) {
      res.status(400).json({ error: "vul een groepsadres in (bijv. 4/1/10)" });
      return;
    }
    updateConfig((draft) => {
      if (!draft.displayPanel) draft.displayPanel = {};
      if (body.data.enabled) {
        draft.displayPanel.useOutdoorTemperature = true;
        draft.displayPanel.temperatureGa = ga;
        delete draft.displayPanel.temperatureRoomId;
        delete draft.displayPanel.temperatureRoomName;
      } else {
        draft.displayPanel.useOutdoorTemperature = false;
        delete draft.displayPanel.temperatureGa;
      }
    });
    const cfg = getConfig();
    try {
      await bus.refreshGroupAddresses(collectAllGAs(cfg));
    } catch (err) {
      logger.warn({ err }, "KNX GA refresh after outdoor temp failed");
    }
    ws.broadcastConfigChanged(getConfigVersion());
    res.json({
      ok: true,
      useOutdoorTemperature: cfg.displayPanel?.useOutdoorTemperature === true,
      temperatureGa: cfg.displayPanel?.temperatureGa ?? null
    });
  });

  r.post("/config/reload", requireAuth, requireInstaller, async (_req, res) => {
    const cfg = loadConfig();
    syncGo2rtcProcessAfterConfigWritten(writeGo2rtcConfig(cfg));
    void syncVoipFromConfig(cfg);
    scheduler.reschedule();
    logicReschedule();
    logSampler.refresh();
    media.rebuild(cfg);
    lutron.rebuild(cfg);
    try {
      await bus.refreshGroupAddresses(collectAllGAs(cfg));
    } catch (err) {
      logger.warn({ err }, "KNX GA refresh after reload failed");
    }
    pushKnxClockNow();
    energyRuntime.refresh();
    ws.broadcastConfigChanged(getConfigVersion());
    res.json({
      ok: true,
      floors: cfg.floors.length,
      version: getConfigVersion()
    });
  });

  /** Herstart backend: Docker via container-restart; lokaal via nieuw proces. */
  r.post("/admin/restart", requireAuth, requireInstaller, (req: AuthedRequest, res) => {
    logger.warn({ userId: req.user?.sub }, "admin requested backend restart");
    res.status(200).json({
      ok: true,
      message: "Backend wordt opnieuw opgestart."
    });
    res.on("finish", () => {
      scheduleAdminProcessRestart();
    });
  });

  r.get("/installer/remote", requireAuth, requireInstaller, (_req, res) => {
    res.json(readRemoteEnrollStatus());
  });

  r.post("/installer/remote", requireAuth, requireInstaller, (req: AuthedRequest, res) => {
    const code = normalizeEnrollCode((req.body as { code?: unknown })?.code);
    if (!code) {
      res.status(400).json({
        error: "bad_code",
        message: "Code klopt niet. Verwacht vier tekens, een streepje, vier tekens."
      });
      return;
    }
    const result = requestRemoteEnroll(code, req.user?.username || "installer");
    if (!result.ok) {
      res.status(result.status).json({ error: result.error, message: result.message });
      return;
    }
    res.json(result.status);
  });

  r.get("/admin/update", requireAuth, requireInstaller, (_req, res) => {
    res.json(readServerUpdateStatus());
  });

  r.post("/admin/update", requireAuth, requireInstaller, (req: AuthedRequest, res) => {
    const result = requestServerUpdate(req.user?.username || "admin");
    if (!result.ok) {
      res.status(result.status).json({
        error: result.error,
        message: result.message
      });
      return;
    }
    res.json({ ok: true, ...result.status });
  });

  r.get("/admin/host-network", requireAuth, requireInstaller, async (req: AuthedRequest, res) => {
    confirmHostNetworkIfReached(
      req.user?.username || "installer",
      req.headers.host,
      req.socket.localAddress
    );
    res.json(await readHostNetwork());
  });

  r.post("/admin/host-network", requireAuth, requireInstaller, (req: AuthedRequest, res) => {
    const body = (req.body ?? {}) as {
      mode?: unknown;
      address?: unknown;
      prefix?: unknown;
      gateway?: unknown;
      dns?: unknown;
    };
    if (body.mode !== "dhcp" && body.mode !== "static") {
      res.status(400).json({
        error: "bad_mode",
        message: "Kies dhcp of static."
      });
      return;
    }
    const dns = Array.isArray(body.dns)
      ? body.dns.filter((d): d is string => typeof d === "string")
      : [];
    const result = requestHostNetwork({
      mode: body.mode,
      address: typeof body.address === "string" ? body.address : undefined,
      prefix: typeof body.prefix === "number" ? body.prefix : undefined,
      gateway: typeof body.gateway === "string" ? body.gateway : undefined,
      dns,
      by: req.user?.username || "installer"
    });
    if (!result.ok) {
      res.status(result.status).json({ error: result.error, message: result.message });
      return;
    }
    res.json({
      ok: true,
      mode: body.mode,
      address: typeof body.address === "string" ? body.address : null
    });
  });

  r.put("/admin/auto-update", requireAuth, requireInstaller, (req, res) => {
    const enabled = (req.body as { enabled?: boolean })?.enabled;
    if (typeof enabled !== "boolean") {
      res.status(400).json({ error: "missing_enabled", message: "enabled (bool) verplicht" });
      return;
    }
    updateConfig((draft) => {
      draft.autoUpdate = enabled;
    });
    res.json({ ok: true, autoUpdate: enabled });
  });

  r.put("/admin/update-channel", requireAuth, requireInstaller, (req, res) => {
    const channel = (req.body as { channel?: unknown })?.channel;
    if (channel !== "stable" && channel !== "beta") {
      res.status(400).json({
        error: "bad_channel",
        message: "channel moet stable of beta zijn"
      });
      return;
    }
    updateConfig((draft) => {
      draft.updateChannel = channel;
    });
    // Volgende /api/version?refresh=1 moet meteen het nieuwe kanaal checken,
    // niet de 15s force-cache van stable/beta hergebruiken.
    clearGithubLatestCache();
    res.json({ ok: true, updateChannel: channel });
  });

  r.get("/installer/house", requireAuth, requireInstaller, (_req, res) => {
    const house = installerHouseForClient(getConfig());
    res.json({ ...house, configVersion: getConfigVersion() });
  });

  /**
   * Versleutelde backup (AES-256-GCM). Body: `{ password }`.
   * Plaintext download is bewust weg — secrets horen niet onbeschermd op USB/mail.
   */
  r.post("/installer/house/backup", requireAuth, requireInstaller, (req, res) => {
    const password = String((req.body as { password?: unknown })?.password ?? "");
    const bad = rejectedBackupPassword(password);
    if (bad) {
      res.status(400).json({ error: bad });
      return;
    }
    let raw: string;
    try {
      raw = readConfigFileText();
    } catch (err) {
      logger.warn({ err }, "house.json backup lezen mislukt");
      res.status(404).json({ error: "house.json ontbreekt op deze server" });
      return;
    }
    try {
      const envelope = encryptHouseBackup(raw, password);
      const day = new Date().toISOString().slice(0, 10);
      res.setHeader("Content-Type", "application/json; charset=utf-8");
      res.setHeader(
        "Content-Disposition",
        `attachment; filename="house-${day}.archie-bak.json"`
      );
      res.json(envelope);
    } catch (err) {
      logger.warn({ err }, "house backup encryptie mislukt");
      res.status(500).json({ error: "backup versleutelen mislukt" });
    }
  });

  /**
   * Replace house.json with a full backup file. Does not merge secrets from
   * the house that is currently on disk — the file is the source of truth.
   */
  async function replaceHouse(
    raw: unknown,
    res: import("express").Response,
    action: string
  ): Promise<void> {
    if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
      res.status(400).json({ error: "geen huisbestand" });
      return;
    }
    await applyPlaintextPasswords(raw);
    await applyKnxAlarmPin(raw);
    normalizeHouseCamerasRaw(raw);
    normalizeHouseIntercomsRaw(raw);
    const parsed = validateHouseJson(raw);
    if (!parsed.ok) {
      res.status(400).json({ error: "validation failed", issues: parsed.errors });
      return;
    }
    const next = parsed.data;
    normalizeVoip(next);
    const userErr = assertUsersHaveHashes(next);
    if (userErr) {
      res.status(400).json({ error: userErr });
      return;
    }
    const issues = [
      ...validateFireplaceSemantics(next),
      ...validateIntercomSemantics(next),
      ...validateVoipSemantics(next),
      ...validateRgbwWwSemantics(next),
      ...validateLutronSemantics(next),
      ...validateLutronLoadOutputSemantics(next)
    ];
    if (issues.length > 0) {
      res.status(400).json({ error: "validation failed", issues });
      return;
    }
    persistConfig(next);
    syncGo2rtcProcessAfterConfigWritten(writeGo2rtcConfig(getConfig()));
    void syncVoipFromConfig(getConfig());
    scheduler.reschedule();
    logicReschedule();
    logSampler.refresh();
    media.rebuild(getConfig());
    lutron.rebuild(getConfig());
    try {
      await bus.refreshGroupAddresses(collectAllGAs(getConfig()));
    } catch (err) {
      logger.warn({ err }, `KNX GA refresh after ${action} failed`);
    }
    pushKnxClockNow();
    energyRuntime.refresh();
    const version = getConfigVersion();
    ws.broadcastConfigChanged(version);
    logger.warn({ action, version }, "house.json vervangen");
    res.json({ ok: true, version });
  }

  r.post("/installer/house/restore", requireAuth, requireInstaller, async (req: AuthedRequest, res) => {
    logger.warn({ userId: req.user?.sub }, "house restore requested");
    let raw: unknown = req.body;
    // Versleutelde backup: wachtwoord alleen in de request, niet in het bestand.
    if (isEncryptedHouseBackup(raw)) {
      const pw = String((req.body as { password?: unknown })?.password ?? "");
      if (!pw) {
        res.status(400).json({
          error: "wachtwoord verplicht voor versleutelde backup"
        });
        return;
      }
      try {
        const { password: _pw, ...envelope } = req.body as Record<
          string,
          unknown
        >;
        void _pw;
        raw = JSON.parse(
          decryptHouseBackup(envelope as EncryptedHouseBackup, pw)
        );
      } catch (err) {
        const msg =
          err instanceof Error ? err.message : "ontsleutelen mislukt";
        res.status(400).json({ error: msg });
        return;
      }
    }
    keepUpdateChannel(raw);
    await replaceHouse(raw, res, "restore");
  });

  r.post("/installer/house/factory-reset", requireAuth, requireInstaller, async (req: AuthedRequest, res) => {
    logger.warn({ userId: req.user?.sub }, "house factory reset requested");
    let raw: unknown;
    try {
      raw = readFactoryHouseJson();
    } catch (err) {
      logger.warn({ err }, "factory template unreadable");
      res.status(500).json({ error: "leeg huisbestand ontbreekt op deze server" });
      return;
    }
    if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
      res.status(500).json({ error: "leeg huisbestand is ongeldig" });
      return;
    }
    // Gebruikers uit house.empty.json (admin + fabriekshash → admin/admin).
    // Sessies van alle vorige accounts intrekken.
    for (const u of getConfig().users ?? []) {
      revokeAllForUser(u.id);
    }
    // Sidecar-state buiten house.json (IP’s, zones, catalogus, foto’s, …).
    clearGaCatalog();
    clearAllIntercomCaptures();
    clearSpotifyStore();
    await resetSatelFactoryConfig();
    // Geen vast SIP-LAN-IP meenemen uit template/backup-paden: na verhuizing
    // moeten clients via live detectie of lege host naar de nieuwe NUC.
    if (typeof raw === "object" && raw !== null && !Array.isArray(raw)) {
      const voip = (raw as { voip?: { host?: unknown } }).voip;
      if (voip && typeof voip === "object") delete voip.host;
    }
    await replaceHouse(raw, res, "factory-reset");
  });

  r.put("/installer/house", requireAuth, requireInstaller, async (req, res) => {
    keepUpdateChannel(req.body);
    const previous = getConfig();
    const bodyRec = req.body as Record<string, unknown>;
    // Optimistic concurrency: If-Match / body.configVersion.
    const ifMatchRaw =
      req.get("if-match") ??
      (typeof bodyRec.configVersion === "number" || typeof bodyRec.configVersion === "string"
        ? String(bodyRec.configVersion)
        : null);
    if (ifMatchRaw != null && ifMatchRaw.trim() !== "") {
      const expected = Number(String(ifMatchRaw).replace(/"/g, "").trim());
      const current = getConfigVersion();
      if (Number.isFinite(expected) && expected !== current) {
        return res.status(409).json({
          error: "version conflict",
          message: "Huisconfig is elders gewijzigd — herlaad en probeer opnieuw.",
          version: current
        });
      }
    }
    delete bodyRec.configVersion;
    const usersKeyPresent = Object.prototype.hasOwnProperty.call(bodyRec, "users");
    // Zonder `users` in de body: bestaande accounts behouden (geen stille wipe).
    if (!usersKeyPresent) {
      bodyRec.users = structuredClone(previous.users ?? []);
    } else if (!Array.isArray(bodyRec.users)) {
      return res.status(400).json({ error: "users must be an array (empty = wipe)" });
    }
    const incomingUsers = bodyRec.users;
    const credErr = assertUserLoginCredentials(
      Array.isArray(incomingUsers)
        ? (incomingUsers as Array<{
            id?: string;
            username?: string;
            password?: unknown;
          }>)
        : undefined,
      previous.users ?? []
    );
    if (credErr) return res.status(400).json({ error: credErr });

    await applyPlaintextPasswords(req.body);
    await applyKnxAlarmPin(req.body);
    normalizeHouseCamerasRaw(req.body);
    normalizeHouseIntercomsRaw(req.body);
    const parsed = validateHouseJson(req.body);
    if (!parsed.ok) {
      return res
        .status(400)
        .json({ error: "validation failed", issues: parsed.errors });
    }
    const next = parsed.data;
    mergePasswordHashes(next, previous);
    mergeKnxAlarmPin(next, previous);
    exclusiveAlarm(next, previous);
    mergeLutronTelnetPasswords(next, previous);
    mergeVoipSecrets(next, previous);
    normalizeVoip(next);
    const userErr = assertUsersHaveHashes(next);
    if (userErr) return res.status(400).json({ error: userErr });
    const fpIssues = validateFireplaceSemantics(next);
    if (fpIssues.length > 0) {
      return res.status(400).json({ error: "validation failed", issues: fpIssues });
    }
    const icIssues = validateIntercomSemantics(next);
    if (icIssues.length > 0) {
      return res.status(400).json({ error: "validation failed", issues: icIssues });
    }
    const voipIssues = validateVoipSemantics(next);
    if (voipIssues.length > 0) {
      return res.status(400).json({ error: "validation failed", issues: voipIssues });
    }
    const rgbIssues = validateRgbwWwSemantics(next);
    if (rgbIssues.length > 0) {
      return res.status(400).json({ error: "validation failed", issues: rgbIssues });
    }
    const lutronIssues = validateLutronSemantics(next);
    if (lutronIssues.length > 0) {
      return res.status(400).json({ error: "validation failed", issues: lutronIssues });
    }
    const lutronLoadIssues = validateLutronLoadOutputSemantics(next);
    if (lutronLoadIssues.length > 0) {
      return res.status(400).json({ error: "validation failed", issues: lutronLoadIssues });
    }
    persistConfig(next);
    // Verwijderde users: sessies intrekken (ook bij expliciete lege users[]).
    const nextIds = new Set((next.users ?? []).map((u) => u.id));
    for (const prev of previous.users ?? []) {
      if (nextIds.has(prev.id)) continue;
      const n = revokeAllForUser(prev.id);
      if (n > 0) {
        logger.info({ user: prev.username, n }, "house save: sessies ingetrokken");
      }
    }
    syncGo2rtcProcessAfterConfigWritten(writeGo2rtcConfig(getConfig()));
    void syncVoipFromConfig(getConfig());
    scheduler.reschedule();
    logicReschedule();
    logSampler.refresh();
    media.rebuild(getConfig());
    lutron.rebuild(getConfig());
    try {
      await bus.refreshGroupAddresses(collectAllGAs(getConfig()));
    } catch (err) {
      logger.warn({ err }, "KNX GA refresh after installer save failed");
    }
    pushKnxClockNow();
    energyRuntime.refresh();
    const version = getConfigVersion();
    ws.broadcastConfigChanged(version);
    res.json({ ok: true, version });
  });

  r.get("/installer/knx-status", requireAuth, requireInstaller, (_req, res) => {
    res.json(bus.getStatus());
  });

  /**
   * Parse a KNX Group Address XML (ETS export or Archie Groepsadressentool).
   * Returns a preview: a proposal of hoofdfunctie-devices per floor/room plus
   * the full searchable GA catalog. Persists the catalog immediately (harmless
   * reference data) but does NOT touch house.json — the installer confirms the
   * device proposal in the UI, which then merges + saves via PUT /installer/house.
   */
  r.post("/installer/import-knx", requireAuth, requireInstaller, (req, res) => {
    const xml =
      typeof req.body === "string"
        ? req.body
        : typeof req.body?.xml === "string"
          ? (req.body.xml as string)
          : "";
    if (!xml.trim()) {
      return res.status(400).json({ error: "geen XML ontvangen" });
    }
    try {
      const result = parseKnxExport(xml);
      if (result.catalog.length === 0) {
        return res
          .status(400)
          .json({ error: "geen groepsadressen gevonden in dit bestand" });
      }
      persistGaCatalog(result.catalog);
      logger.info(
        {
          addresses: result.stats.addresses,
          devices: result.stats.devices,
          floors: result.stats.floors,
          rooms: result.stats.rooms,
        },
        "KNX XML import parsed"
      );
      res.json(result);
    } catch (err) {
      logger.warn({ err }, "KNX XML import failed");
      res.status(400).json({
        error: err instanceof Error ? err.message : "import mislukt",
      });
    }
  });

  /** Searchable GA catalog for the installer GA fields (name + address + DPT). */
  r.get("/installer/knx-ga", requireAuth, requireInstaller, (_req, res) => {
    res.json({ catalog: loadGaCatalog() });
  });

  r.get("/installer/lutron-status", requireAuth, requireInstaller, (_req, res) => {
    res.json(lutronStatusPayload(lutron));
  });

  r.post("/installer/lutron-pair", requireAuth, requireInstaller, async (req, res) => {
    try {
      const host = typeof req.body?.host === "string" ? req.body.host : undefined;
      await lutron.pairProcessor(host);
      res.json({ ok: true, ...lutronStatusPayload(lutron) });
    } catch (err) {
      logger.warn({ err }, "QSX koppelen mislukt");
      res.status(400).json({
        error: err instanceof Error ? err.message : "Koppelen mislukt"
      });
    }
  });

  r.get("/installer/lutron-buttons", requireAuth, requireInstaller, async (_req, res) => {
    try {
      const buttons = await lutron.listButtons();
      res.json({ buttons });
    } catch (err) {
      logger.warn({ err }, "QSX knoppen ophalen mislukt");
      res.status(400).json({
        error: err instanceof Error ? err.message : "Knoppen ophalen mislukt"
      });
    }
  });

  r.get("/installer/lutron-monitor", requireAuth, requireInstaller, (req, res) => {
    const since = Number(req.query.since);
    const button = Number(req.query.button);
    res.json(
      lutron.monitorEvents(
        Number.isFinite(since) ? since : 0,
        Number.isFinite(button) && button >= 1 ? button : undefined
      )
    );
  });

  r.get("/installer/lutron-zones", requireAuth, requireInstaller, async (_req, res) => {
    try {
      const zones = await lutron.listZones();
      res.json({ zones });
    } catch (err) {
      logger.warn({ err }, "QSX zones ophalen mislukt");
      res.status(400).json({
        error: err instanceof Error ? err.message : "Zones ophalen mislukt"
      });
    }
  });

  r.post("/installer/lutron-reconnect", requireAuth, requireInstaller, (_req, res) => {
    try {
      lutron.reconnect();
      res.json({ ok: true, ...lutronStatusPayload(lutron) });
    } catch (err) {
      logger.warn({ err }, "Lutron manual reconnect failed");
      res.status(500).json({
        error: err instanceof Error ? err.message : "reconnect failed",
        ...lutronStatusPayload(lutron)
      });
    }
  });

  r.post("/installer/knx-reconnect", requireAuth, requireInstaller, async (_req, res) => {
    try {
      await bus.reconnect();
      res.json({ ok: true, ...bus.getStatus() });
    } catch (err) {
      logger.warn({ err }, "KNX manual reconnect failed");
      res.status(500).json({
        error: err instanceof Error ? err.message : "reconnect failed",
        ...bus.getStatus()
      });
    }
  });

  r.post("/installer/sonos-probe", requireAuth, requireInstaller, async (req, res) => {
    const host = req.body?.host as string | undefined;
    const portRaw = req.body?.port;
    const port =
      portRaw === undefined || portRaw === ""
        ? 1400
        : Number(portRaw);
    const p = Number.isFinite(port) ? Math.trunc(port) : 1400;
    const result = await probeSonos(host ?? "", p);
    res.json(result);
  });

  r.post("/installer/heos-probe", requireAuth, requireInstaller, async (req, res) => {
    const host = req.body?.host as string | undefined;
    const portRaw = req.body?.port;
    const port =
      portRaw === undefined || portRaw === ""
        ? 1255
        : Number(portRaw);
    const p = Number.isFinite(port) ? Math.trunc(port) : 1255;
    const result = await probeHeos(host ?? "", p);
    res.json(result);
  });

  r.post("/installer/camera-probe", requireAuth, requireInstaller, async (req, res) => {
    const result = await probeCameraStreams({
      rtsp: req.body?.rtsp as string | undefined,
      previewRtsp: req.body?.previewRtsp as string | undefined,
      codec: req.body?.codec as string | undefined
    });
    res.json(result);
  });

  r.post(
    "/installer/voip/test-ring",
    requireAuth,
    requireInstaller,
    async (req: AuthedRequest, res) => {
      const groupId = String(req.body?.groupId ?? "").trim();
      const intercomId = String(req.body?.intercomId ?? "").trim();
      if (!groupId || !intercomId) {
        return res.status(400).json({
          error: "groupId en intercomId zijn verplicht."
        });
      }
      const result = await testRingGroup({ groupId, intercomId });
      if (!result.overlay) {
        return res.status(400).json({ error: result.error ?? "Oproep-test mislukt." });
      }
      logger.info(
        {
          by: req.user?.username,
          groupId,
          intercomId,
          sip: result.sip
        },
        "installer test-ring"
      );
      res.json({ ok: true, ...result });
    }
  );

  /**
   * Installer: deuropener testen met de instellingen uit het formulier
   * (ook niet-opgeslagen). Leeg DoorBird-wachtwoord = opgeslagen wachtwoord.
   */
  r.post(
    "/installer/intercoms/test-release",
    requireAuth,
    requireInstaller,
    async (req: AuthedRequest, res) => {
      const draft = req.body?.device as IntercomDevice | undefined;
      if (!draft || typeof draft !== "object" || typeof draft.intercom !== "object") {
        return res.status(400).json({ error: "Intercom ontbreekt." });
      }
      const ic = structuredClone(draft);
      const saved = collectIntercoms(getConfig()).find((i) => i.id === ic.id);
      const db = ic.intercom.doorbird;
      if (db && !db.password && saved?.intercom.doorbird?.password) {
        db.password = saved.intercom.doorbird.password;
      }
      const mode = effectiveIntercomReleaseMode(ic);
      if (!intercomSupportsRelease(ic)) {
        const hint =
          mode === "knx"
            ? "Vul het KNX-schrijfadres voor deur open in."
            : mode === "http"
              ? "Vul de HTTP-URL in."
              : mode === "dtmf"
                ? "DTMF werkt tijdens een gesprek. Of vul KNX / DoorBird-HTTP in."
                : "Vul IP, gebruikersnaam en wachtwoord van de DoorBird in.";
        return res.status(400).json({ error: hint, mode });
      }
      const relayRaw = req.body?.relay;
      const relay =
        typeof relayRaw === "string" && relayRaw.trim().length > 0
          ? relayRaw.trim()
          : undefined;
      try {
        await releaseDoor(ic, bus, relay ? { relay } : undefined);
        logger.info(
          { by: req.user?.username, id: ic.id, mode, relay: relay ?? null },
          "installer test-release"
        );
        res.json({ ok: true, mode });
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        res.status(502).json({ error: msg, mode });
      }
    }
  );

  /* ----------------------------- Media bases ------------------------- */

  const mediaBase = () =>
    (process.env.MEDIA_BASE_URL ?? "http://localhost:1984").replace(/\/+$/, "");
  const apiBase = () =>
    (process.env.PUBLIC_API_BASE ?? "").replace(/\/+$/, "");
  const clientApiBase = (req: import("express").Request) => {
    const env = apiBase();
    if (env) return env;
    return hlsClientBase(req);
  };
  // Playlist-URL's volgen de host van dit verzoek. PUBLIC_API_BASE kan het
  // LAN-adres zijn; een telefoon buitenshuis kan die segmenten niet ophalen.
  const hlsClientBase = (req: import("express").Request) => {
    const proto = (req.get("x-forwarded-proto") ?? req.protocol ?? "http")
      .split(",")[0]
      ?.trim();
    const host = (req.get("x-forwarded-host") ?? req.get("host") ?? "localhost:4000")
      .split(",")[0]
      ?.trim();
    return `${proto}://${host}`;
  };

  /* ------------------------------ Cameras ---------------------------- */
  // Cameras are view-only. No microphone, no backchannel. Period.

  r.get("/cameras", requireAuth, (req: AuthedRequest, res) => {
    const cfg = getConfig();
    // Playlist en snapshot volgen de host van dit verzoek. PUBLIC_API_BASE is
    // het LAN-adres; een telefoon op het cloudadres kan die URL niet laden.
    const base = hlsClientBase(req);
    const media = mediaBase();
    const cams = collectCameras(cfg)
      .filter((c) => mayUseOverviewCamera(req, c))
      .map((c) => publicCamera(c, media, base));
    const extra = collectListedIntercoms(cfg)
      .filter((ic) => mayUseOverviewCamera(req, ic))
      .map((ic) => publicOverviewCamera(ic, media, base));
    res.json({ cameras: [...cams, ...extra] });
  });

  r.get("/cameras/:id", requireAuth, (req: AuthedRequest, res) => {
    const cam = overviewCameraForReq(req);
    if (!cam) return res.status(404).json({ error: "unknown camera" });
    res.json(publicOverviewCamera(cam, mediaBase(), hlsClientBase(req)));
  });

  r.get("/cameras/:id/snapshot", requireAuth, (req, res) =>
    proxySnapshot(req, res, "camera", mediaBase())
  );

  r.post("/cameras/:id/warm", requireAuth, (req: AuthedRequest, res) => {
    const cam = overviewCameraForReq(req);
    if (!cam) return res.status(404).json({ error: "unknown camera" });
    // Antwoord meteen; producer warmt parallel terwijl HLS/WebRTC al starten.
    void warmGo2rtcProducer(mediaBase(), cameraPath(cam), {
      retries: 2,
      timeoutMs: 8_000
    });
    void openWarmHls(mediaBase(), cameraPath(cam)).catch(() => undefined);
    return res.json({ warmed: true });
  });

  r.get("/cameras/:id/hls.m3u8", requireAuth, async (req: AuthedRequest, res) => {
    const cam = overviewCameraForReq(req);
    if (!cam) return res.status(404).end();
    if (cam.type === "camera" && cam.camera.directHls) {
      return res.redirect(cam.camera.directHls);
    }
    const p = cameraPath(cam);
    const playback = hlsPlaybackKey(req, "cameras", cam.id);
    try {
      const opened = await openWarmHls(mediaBase(), p);
      const url = opened.url;
      noteHlsMasterOpened(playback);
      const primed = await primeServedPlaylist(url, opened.body, playback);
      const body = rewriteHlsPlaylist(
        primed,
        cam.id,
        hlsClientBase(req),
        url
      );
      res.setHeader("content-type", "application/vnd.apple.mpegurl");
      res.setHeader("cache-control", "no-store");
      return res.send(body);
    } catch (err) {
      logger.warn({ err, id: cam.id }, "hls manifest proxy failed");
      return res.status(502).json({ error: "hls unavailable" });
    }
  });

  // Must be a path-scoped route. `r.use(requireAuth, …)` without a prefix
  // also wraps every later route — including unauthenticated Spotify
  // `/tls-ok` and `/callback`, which then return `{ error: "missing token" }`.
  r.get("/cameras/:id/hls-seg/*", requireAuth, async (req: AuthedRequest, res) => {
    const cam = overviewCameraForReq(req);
    if (!cam) return res.status(404).end();
    const rest = typeof req.params[0] === "string" ? req.params[0] : "";
    if (!rest) return res.status(404).end();
    const q = req.originalUrl.includes("?")
      ? req.originalUrl.slice(req.originalUrl.indexOf("?"))
      : "";
    if (!hlsUpstreamPathAllowed(rest, q, cam)) {
      return res.status(403).json({ error: "hls path rejected" });
    }
    const upstreamUrl = `${mediaBase()}/api/${rest}${q}`;
    try {
      await proxyHlsBody(
        res,
        upstreamUrl,
        cam.id,
        hlsClientBase(req),
        "cameras",
        hlsPlaybackKey(req, "cameras", cam.id)
      );
    } catch (err) {
      logger.warn({ err, id: cam.id, path: rest }, "hls segment proxy failed");
      res.status(502).json({ error: "hls segment unavailable" });
    }
  });

  r.post("/cameras/:id/webrtc", requireAuth, async (req: AuthedRequest, res) => {
    const cam = overviewCameraForReq(req);
    if (!cam) return res.status(404).json({ error: "unknown camera" });
    // Strip any sendonly/sendrecv audio from the offer just in case a
    // modified client tries to push mic audio through the camera path.
    const offer = req.body as { type: string; sdp: string };
    if (!offer?.sdp || !offer?.type)
      return res.status(400).json({ error: "bad offer" });
    if (/a=sendrecv|a=sendonly/.test(offer.sdp) && /m=audio/.test(offer.sdp)) {
      logger.warn(
        { id: cam.id },
        "client tried to enable mic on a camera – rejecting"
      );
      return res.status(403).json({ error: "microphone not allowed on cameras" });
    }
    await forwardSignalling(req, res, cameraPath(cam), mediaBase());
  });

  /* ----------------------------- Intercoms --------------------------- */
  // Intercoms = WebRTC + talk + door release + ring event.

  r.get("/intercoms", requireAuth, (req: AuthedRequest, res) => {
    const list = collectIntercoms(getConfig()).filter((i) =>
      canViewIntercom(req, i.id)
    );
    const base = hlsClientBase(req);
    res.json({
      intercoms: list.map((c) => {
        const pub = publicIntercom(c, mediaBase(), base);
        return {
          ...pub,
          canRelease: pub.canRelease && canReleaseIntercom(req, c.id)
        };
      })
    });
  });

  r.get("/intercoms/:id", requireAuth, (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    const pub = publicIntercom(ic, mediaBase(), hlsClientBase(req));
    res.json({
      ...pub,
      canRelease: pub.canRelease && canReleaseIntercom(req, ic.id)
    });
  });

  r.get("/intercoms/:id/snapshot", requireAuth, (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).end();
    return proxySnapshot(req, res, "intercom", mediaBase());
  });

  r.get("/intercoms/:id/captures", requireAuth, (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    res.json({ captures: listIntercomCaptures(req.params.id) });
  });

  r.get(
    "/intercoms/:id/captures/:captureId",
    requireAuth,
    (req: AuthedRequest, res) => {
      if (!canViewIntercom(req, req.params.id)) return res.status(403).end();
      const buf = readIntercomCaptureJpeg(req.params.id, req.params.captureId);
      if (!buf) return res.status(404).end();
      res.setHeader("Cache-Control", "private, max-age=86400");
      res.type("jpeg").send(buf);
    }
  );

  r.delete(
    "/intercoms/:id/captures/:captureId",
    requireAuth,
    (req: AuthedRequest, res) => {
      if (!canViewIntercom(req, req.params.id))
        return res.status(403).json({ error: "not allowed" });
      const ok = deleteIntercomCapture(req.params.id, req.params.captureId);
      if (!ok) return res.status(404).json({ error: "unknown capture" });
      res.json({ ok: true });
    }
  );

  r.post("/intercoms/:id/captures", requireAuth, async (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    const meta = await captureIntercomStill({
      intercomId: ic.id,
      source: "manual"
    });
    if (!meta) return res.status(502).json({ error: "capture failed" });
    res.json(meta);
  });

  r.post("/intercoms/:id/warm", requireAuth, (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    void warmGo2rtcProducer(mediaBase(), cameraPath(ic), {
      retries: 2,
      timeoutMs: 8_000
    });
    void openWarmHls(mediaBase(), cameraPath(ic)).catch(() => undefined);
    return res.json({ warmed: true });
  });

  r.post("/intercoms/:id/webrtc", requireAuth, async (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const ic = collectIntercoms(getConfig()).find(
      (i) => i.id === req.params.id
    );
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    // Talk-back is intentional here. No SDP filtering.
    await forwardSignalling(req, res, cameraPath(ic), mediaBase());
  });

  r.get("/intercoms/:id/hls.m3u8", requireAuth, async (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id)) return res.status(403).end();
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).end();
    const p = cameraPath(ic);
    const playback = hlsPlaybackKey(req, "intercoms", ic.id);
    try {
      const opened = await openWarmHls(mediaBase(), p);
      const url = opened.url;
      noteHlsMasterOpened(playback);
      const primed = await primeServedPlaylist(url, opened.body, playback);
      const body = rewriteHlsPlaylist(
        primed,
        ic.id,
        hlsClientBase(req),
        url,
        "intercoms"
      );
      res.setHeader("content-type", "application/vnd.apple.mpegurl");
      res.setHeader("cache-control", "no-store");
      return res.send(body);
    } catch (err) {
      logger.warn({ err, id: ic.id }, "intercom hls manifest proxy failed");
      return res.status(502).json({ error: "hls unavailable" });
    }
  });

  r.get("/intercoms/:id/hls-seg/*", requireAuth, async (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id)) return res.status(403).end();
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).end();
    const rest = typeof req.params[0] === "string" ? req.params[0] : "";
    if (!rest) return res.status(404).end();
    const q = req.originalUrl.includes("?")
      ? req.originalUrl.slice(req.originalUrl.indexOf("?"))
      : "";
    if (!hlsUpstreamPathAllowed(rest, q, ic)) {
      return res.status(403).json({ error: "hls path rejected" });
    }
    const upstreamUrl = `${mediaBase()}/api/${rest}${q}`;
    try {
      await proxyHlsBody(
        res,
        upstreamUrl,
        ic.id,
        hlsClientBase(req),
        "intercoms",
        hlsPlaybackKey(req, "intercoms", ic.id)
      );
    } catch (err) {
      logger.warn(
        { err, id: ic.id, path: rest },
        "intercom hls segment proxy failed"
      );
      res.status(502).json({ error: "hls segment unavailable" });
    }
  });

  /**
   * Geeft de volledige SIP-configuratie terug (inclusief wachtwoord) zodat de
   * app bij opstart kan registreren. Alleen voor geauthenticeerde gebruikers
   * die toegang hebben tot dit intercom.
   */
  r.get("/intercoms/:id/line", requireAuth, (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    res.json({ state: intercomLinePhase(ic.id) });
  });

  r.post("/intercoms/:id/line", requireAuth, async (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const cfg = getConfig();
    const ic = collectIntercoms(cfg).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    const ext = (ic.intercom.sipExt ?? "").trim();
    if (!cfg.voip?.enabled || !ext) {
      return res.status(409).json({
        error: "Deze intercom kan niet gebeld worden.",
        state: intercomLinePhase(ic.id)
      });
    }
    // Niet alleen `kind`: een DoorBird die als "Overig SIP" staat belt ook terug.
    const doorbird = isDoorbirdIntercom(ic);
    if (!doorbird) {
      const regs = voipRegisteredExts();
      if (voipAmiUp() && regs.length > 0 && !regs.includes(ext)) {
        return res.status(409).json({
          error: "De intercom is niet aangemeld op de belcentrale.",
          state: intercomLinePhase(ic.id)
        });
      }
      // Zelfde nummer als een belgroep: from-internal belt dan de groep (dus
      // dit paneel zelf) in plaats van de deur. Asterisk geeft daar 404 op.
      const clash = (cfg.voip?.groups ?? []).find(
        (g) => (g.ext ?? "").trim() === ext
      );
      if (clash) {
        return res.status(409).json({
          error: `De intercom heeft hetzelfde nummer (${ext}) als belgroep "${clash.name}". Geef de deur een eigen SIP-nummer.`,
          state: intercomLinePhase(ic.id)
        });
      }
    }
    const holder = req.user?.sub || "";
    if (!holder || !claimIntercomLine(ic.id, holder)) {
      const state = intercomLinePhase(ic.id);
      return res.status(409).json({
        error:
          state === "ringing"
            ? "Er wordt al aangebeld."
            : "Er is al een gesprek.",
        state
      });
    }
    if (doorbird) {
      const ep = resolveUserEndpoint(cfg, holder);
      const host = sipAdvertiseHost(cfg);
      const panelExt = ep?.ext?.trim() ?? "";
      if (!panelExt || !host) {
        releaseIntercomLine(ic.id, holder);
        return res.status(409).json({
          error: "Dit scherm heeft geen nummer op de belcentrale.",
          state: "idle"
        });
      }
      const regs = voipRegisteredExts();
      if (voipAmiUp() && regs.length > 0 && !regs.includes(panelExt)) {
        releaseIntercomLine(ic.id, holder);
        return res.status(409).json({
          error: "Dit scherm is niet aangemeld op de belcentrale.",
          state: "idle"
        });
      }
      // De DoorBird neemt een INVITE niet op. Zij belt dit paneel; dat neemt meteen op.
      // Geen sip.cgi?action=settings: dat herschrijft de SIP-config en laat de poort stuk.
      voipLogCall("makecall.start", `paneel ${panelExt}`);
      try {
        await doorbirdMakeCall(ic, `sip:${panelExt}@${host}`);
      } catch (err) {
        releaseIntercomLine(ic.id, holder);
        const message = err instanceof Error ? err.message : "DoorBird bellen mislukt.";
        voipLogCall("makecall.fail", message);
        logger.warn({ id: ic.id, panelExt, host, err: message }, "intercom: DoorBird makecall mislukt");
        return res.status(409).json({ error: message, state: "idle" });
      }
      voipLogCall("makecall.ok", `paneel ${panelExt}`);
      return res.json({ state: "dialing", mode: "callback" });
    }
    voipLogCall("panel.dial", `deur ${ext}`);
    res.json({ state: "dialing", target: ext });
  });

  r.post("/intercoms/:id/line/release", requireAuth, (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const holder = req.user?.sub || "";
    releaseIntercomLine(req.params.id, holder);
    res.json({ state: intercomLinePhase(req.params.id) });
  });

  r.get("/intercoms/:id/sip", requireAuth, (req: AuthedRequest, res) => {
    if (!canViewIntercom(req, req.params.id))
      return res.status(403).json({ error: "not allowed" });
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    if (!ic.intercom.sip || ic.intercom.kind !== "sip")
      return res.status(404).json({ error: "no SIP config for this intercom" });
    res.json({ sip: ic.intercom.sip });
  });

  const lanHost = (req: import("express").Request): string => {
    const env = (process.env.PUBLIC_API_BASE ?? "").replace(/\/+$/, "");
    if (env) {
      try {
        const u = new URL(env.includes("://") ? env : `http://${env}`);
        if (u.hostname) return u.hostname;
      } catch {
        /* ignore */
      }
    }
    return (req.get("x-forwarded-host") ?? req.get("host") ?? "127.0.0.1")
      .split(",")[0]
      ?.trim()
      .replace(/:\d+$/, "") || "127.0.0.1";
  };

  const advertisedSipHost = (
    req: import("express").Request,
    cfg: HouseConfig
  ): string => sipAdvertiseHost(cfg) || lanHost(req);

  const voipWebSocketUrl = (req: import("express").Request, cfg: HouseConfig): string => {
    const host = advertisedSipHost(req, cfg);
    const cert = process.env.TLS_CERT_PATH?.trim() || "/data/certs/tls.crt";
    const useWss = !!(cert && fs.existsSync(cert));
    if (useWss) return `wss://${host}:${cfg.voip?.wssPort ?? 8089}/ws`;
    return `ws://${host}:${cfg.voip?.wsPort ?? 8088}/ws`;
  };

  r.get("/voip/me", requireAuth, (req: AuthedRequest, res) => {
    const cfg = getConfig();
    if (!cfg.voip?.enabled) return res.json({ enabled: false });
    const ep = resolveUserEndpoint(cfg, req.user?.sub);
    if (!ep) return res.json({ enabled: true, sip: null });
    const host = advertisedSipHost(req, cfg);
    res.json({
      enabled: true,
      endpointId: ep.id,
      sip: {
        webSocketUrl: voipWebSocketUrl(req, cfg),
        uri: `sip:${ep.ext}@${host}`,
        authorizationUser: ep.ext,
        password: ep.password,
        displayName: ep.name
      }
    });
  });

  r.get("/voip/status", requireAuth, requireInstaller, (req, res) => {
    const cfg = getConfig();
    const regs = new Set(voipRegisteredExts());
    res.json({
      enabled: cfg.voip?.enabled === true,
      amiUp: voipAmiUp(),
      pbx: asteriskProcessStatus(),
      host: sipAdvertiseHost(cfg) ?? parseVoipHost(cfg.voip?.host) ?? "",
      suggestedHost: detectLanInterface()?.address ?? lanHost(req),
      sipPort: cfg.voip?.sipPort ?? 5060,
      endpoints: (cfg.voip?.endpoints ?? []).map((e) => ({
        id: e.id,
        name: e.name,
        ext: e.ext,
        type: e.type,
        userId: e.userId,
        registered: regs.has(e.ext)
      })),
      intercoms: collectIntercoms(cfg).map((ic) => ({
        id: ic.id,
        name: ic.name,
        ext: ic.intercom.sipExt ?? "",
        registered: !!(ic.intercom.sipExt && regs.has(ic.intercom.sipExt))
      }))
    });
  });

  r.post("/voip/endpoints/:id/password", requireAuth, requireInstaller, (req: AuthedRequest, res) => {
    const id = req.params.id;
    const cfg = getConfig();
    if (!cfg.voip?.endpoints?.some((e) => e.id === id)) {
      return res.status(404).json({ error: "onbekend toestel" });
    }
    const newPassword = randomSipPassword();
    updateConfig((draft) => {
      const ep = draft.voip?.endpoints?.find((e) => e.id === id);
      if (!ep) return;
      ep.password = newPassword;
    });
    void syncVoipFromConfig(getConfig());
    res.json({ ok: true, password: newPassword });
  });

  /**
   * HTTP ring-webhook voor DoorBird / 2N / andere intercomsystemen.
   * Geen JWT vereist (DoorBird kan geen Bearer-token meesturen).
   * Beveiliging via optionele `passcode` query-parameter.
   *
   * DoorBird-configuratie (Schedule → HTTP(S) call):
   *   URL: http://<server>:4000/api/webhooks/ring/<intercomId>?passcode=<code>
   *   Method: GET of POST
   *
   * 2N Helios-configuratie (HTTP API Automation):
   *   Hetzelfde URL-formaat; gebruik POST.
   */
  const webhookRingHandler = (req: import("express").Request, res: import("express").Response) => {
    const ic = collectIntercoms(getConfig()).find((i) => i.id === req.params.id);
    if (!ic) return res.status(404).json({ error: "unknown intercom" });

    const expected = (ic.intercom.webhookPasscode ?? "").trim();
    const provided = (
      (req.query.passcode as string | undefined) ??
      req.body?.passcode ??
      ""
    ).trim();

    // Lege passcode = open webhook → weigeren.
    if (expected.length < 8) {
      logger.warn({ id: ic.id, ip: req.ip }, "ring-webhook: passcode ontbreekt of te kort");
      return res.status(403).json({ error: "webhook passcode required" });
    }
    if (provided !== expected) {
      logger.warn({ id: ic.id, ip: req.ip }, "ring-webhook: ongeldige passcode");
      return res.status(403).json({ error: "invalid passcode" });
    }

    const now = Date.now();
    const lastTs = lastRingWebhookTs.get(ic.id) ?? 0;
    if (now - lastTs < RING_WEBHOOK_COOLDOWN_MS) {
      logger.debug({ id: ic.id, ip: req.ip }, "ring-webhook: rate limited");
      return res.status(429).json({ error: "too many requests" });
    }
    lastRingWebhookTs.set(ic.id, now);

    ws.broadcastIntercomRing(ic.id);
    logger.info({ id: ic.id, ip: req.ip, kind: ic.intercom.kind ?? "generic" },
      "ring-webhook: bel ontvangen");
    res.json({ ok: true, id: ic.id });
  };

  r.get("/webhooks/ring/:id", webhookRingHandler);
  r.post("/webhooks/ring/:id", webhookRingHandler);

  r.post("/intercoms/:id/release", requireAuth, async (req: AuthedRequest, res) => {
    if (!canReleaseIntercom(req, req.params.id)) {
      logger.warn(
        { user: req.user?.username, id: req.params.id },
        "door release denied by ACL"
      );
      return res
        .status(403)
        .json({ error: "not allowed to open this door" });
    }
    const ic = collectIntercoms(getConfig()).find(
      (i) => i.id === req.params.id
    );
    if (!ic) return res.status(404).json({ error: "unknown intercom" });
    const relayRaw = req.body?.relay;
    const relay =
      typeof relayRaw === "string" && relayRaw.trim().length > 0
        ? relayRaw.trim()
        : typeof relayRaw === "number"
          ? String(relayRaw)
          : undefined;
    try {
      await releaseDoor(ic, bus, relay ? { relay } : undefined);
      logger.info(
        { user: req.user?.username, id: ic.id, relay: relay ?? null },
        "door released"
      );
      res.json({ ok: true });
    } catch (err) {
      const message = (err as Error).message || "Openen mislukt.";
      logger.warn(
        { err, id: ic.id, mode: effectiveIntercomReleaseMode(ic) },
        "door release failed"
      );
      voipLogCall("release.fail", `${effectiveIntercomReleaseMode(ic)}: ${message}`);
      res.status(400).json({ error: message });
    }
  });

  /* ------------------------------ Scenes ----------------------------- */
  // A scene is a list of KNX writes. Stored in house.json, editable by
  // any authenticated user (unless their ACL explicitly forbids it).

  const SceneActionSchema = z
    .object({
      ga: z.string().regex(/^\d+\/\d+\/\d+$/),
      role: z.enum([
        "switch",
        "dim_value",
        "setpoint",
        "position",
        "scene_number",
        "bit",
        "byte",
        "percent",
        "temperature",
        "raw_bytes",
        "rgb232",
        "pulse"
      ]),
      value: z.union([
        z.boolean(),
        z.number(),
        z.array(z.number().int().min(0).max(255)),
        z.object({
          red: z.number(),
          green: z.number(),
          blue: z.number()
        })
      ]),
      delayMs: z.number().int().min(0).max(30_000).optional(),
      pulseMs: z.number().int().min(50).max(3000).optional()
    })
    .superRefine((data, ctx) => {
      if (data.role === "pulse") {
        return;
      }
      if (data.role === "raw_bytes") {
        if (!Array.isArray(data.value)) {
          ctx.addIssue({
            code: z.ZodIssueCode.custom,
            message: "raw_bytes requires value as number[]",
            path: ["value"]
          });
        }
        return;
      }
      if (data.role === "rgb232") {
        const okArr = Array.isArray(data.value) && data.value.length >= 3;
        const okObj =
          typeof data.value === "object" &&
          data.value !== null &&
          !Array.isArray(data.value) &&
          "red" in data.value &&
          "green" in data.value &&
          "blue" in data.value;
        if (!okArr && !okObj) {
          ctx.addIssue({
            code: z.ZodIssueCode.custom,
            message: "rgb232 requires [r,g,b] or {red,green,blue}",
            path: ["value"]
          });
        }
        return;
      }
      if (Array.isArray(data.value) || (typeof data.value === "object" && data.value !== null)) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          message: "value must be boolean or number for this role",
          path: ["value"]
        });
      }
    });

  const SceneMediaActionSchema = z.discriminatedUnion("kind", [
    z.object({
      deviceId: z.string().min(1).max(64),
      kind: z.literal("transport"),
      action: z.enum(["play", "pause", "stop", "next", "previous"]),
      delayMs: z.number().int().min(0).max(30_000).optional()
    }),
    z.object({
      deviceId: z.string().min(1).max(64),
      kind: z.literal("volume"),
      value: z.number().min(0).max(100),
      delayMs: z.number().int().min(0).max(30_000).optional()
    }),
    z.object({
      deviceId: z.string().min(1).max(64),
      kind: z.literal("mute"),
      muted: z.boolean(),
      delayMs: z.number().int().min(0).max(30_000).optional()
    }),
    z.object({
      deviceId: z.string().min(1).max(64),
      kind: z.literal("preset"),
      presetId: z.string().min(1).max(120),
      presetName: z.string().max(120).optional(),
      uri: z.string().max(512).optional(),
      delayMs: z.number().int().min(0).max(30_000).optional()
    })
  ]);

  const SceneSchema = z.object({
    id: z.string().min(1).max(64),
    name: z.string().min(1).max(60),
    icon: z.string().max(40).optional(),
    color: z.string().max(10).optional(),
    buildingId: z.string().min(1).max(64).optional(),
    buildingIds: z.array(z.string().min(1).max(64)).max(32).optional(),
    actions: z.array(SceneActionSchema).max(1024),
    mediaActions: z.array(SceneMediaActionSchema).max(16).optional(),
    knx: z
      .object({
        ga: z.string().min(1).max(20),
        number: z.number().int().min(1).max(64)
      })
      .optional(),
    members: z.array(z.string().min(1).max(80)).max(64).optional()
  });

  r.post("/scenes/:id/run", requireAuth, async (req: AuthedRequest, res) => {
    const cfg = getConfig();
    const hit = findScene(cfg, req.params.id);
    if (!hit) return res.status(404).json({ error: "unknown scene" });
    const u = currentUser(req);
    if (!isStaffRole(req.user?.role) && !isStaffRole(u?.role)) {
      if (hit.scope === "room" && hit.roomId) {
        const scrubbed = publicConfig(cfg, req.user!.role, req.user!.sub);
        const stillVisible = scrubbed.floors.some((f) =>
          f.rooms.some((r) => r.id === hit.roomId)
        );
        if (!stillVisible)
          return res.status(403).json({ error: "room not allowed" });
      } else if (!aclAllows(u?.access?.scenes, hit.scene.id)) {
        return res.status(403).json({ error: "scene not allowed" });
      }
      const deny = scenePayloadAllowed(u, req.user?.role, cfg, hit.scene);
      if (deny) return res.status(403).json({ error: deny });
    }
    try {
      await runScene(hit.scene, bus, cfg, media);
      res.json({ ok: true, sceneId: hit.scene.id });
    } catch (err) {
      logger.warn({ err, id: hit.scene.id }, "scene run failed");
      res.status(500).json({ error: (err as Error).message });
    }
  });

  r.get("/rooms/:roomId/scenes/listen", requireAuth, (req: AuthedRequest, res) => {
    if (!canLearnKnxScenes(req))
      return res.status(403).json({ error: "scene inlezen niet toegestaan" });
    const room = findRoom(getConfig(), req.params.roomId);
    if (!room) return res.status(404).json({ error: "unknown room" });
    res.json(getListenStatus(room.id));
  });

  r.post("/rooms/:roomId/scenes/listen", requireAuth, async (req: AuthedRequest, res) => {
    if (!canLearnKnxScenes(req))
      return res.status(403).json({ error: "scene inlezen niet toegestaan" });
    const room = findRoom(getConfig(), req.params.roomId);
    if (!room) return res.status(404).json({ error: "unknown room" });
    const action = (req.body as { action?: string })?.action ?? "start";
    try {
      if (action === "stop") {
        stopListen();
        res.json({ ok: true, listening: false });
        return;
      }
      const started = await startListen(room.id, req.user?.sub ?? "");
      res.json({
        ok: true,
        listening: true,
        watching: started.watching,
        unknownFallback: started.unknownFallback
      });
    } catch (err) {
      res.status(400).json({ error: (err as Error).message });
    }
  });

  r.post("/rooms/:roomId/scenes/learn", requireAuth, async (req: AuthedRequest, res) => {
    if (!canLearnKnxScenes(req))
      return res.status(403).json({ error: "scene inlezen niet toegestaan" });
    const parsed = z
      .object({
        ga: z.string().min(3).max(20),
        number: z.number().int().min(1).max(64),
        extraRoomIds: z.array(z.string()).max(8).optional(),
        memberIds: z.array(z.string()).max(80).optional(),
        name: z.string().min(1).max(80).optional(),
        src: z.string().max(20).optional(),
        switchName: z.string().max(80).optional(),
        buttonName: z.string().max(80).optional()
      })
      .safeParse(req.body);
    if (!parsed.success)
      return res.status(400).json({ error: "bad learn", issues: parsed.error.issues });
    try {
      const result = await learnKnxScene({
        roomId: req.params.roomId,
        ga: parsed.data.ga,
        number: parsed.data.number,
        memberIds: parsed.data.memberIds,
        name: parsed.data.name,
        src: parsed.data.src,
        switchName: parsed.data.switchName,
        buttonName: parsed.data.buttonName
      });
      await bus.refreshGroupAddresses(collectAllGAs(getConfig()));
      ws.broadcastConfigChanged(getConfigVersion());
      res.json({ ok: true, scene: result.scene, members: result.members });
    } catch (err) {
      logger.warn({ err }, "knx scene learn failed");
      res.status(500).json({ error: (err as Error).message });
    }
  });

  r.post("/scenes/:id/store", requireAuth, async (req: AuthedRequest, res) => {
    if (!canLearnKnxScenes(req))
      return res.status(403).json({ error: "scene inlezen niet toegestaan" });
    const hit = findScene(getConfig(), req.params.id);
    if (!hit) return res.status(404).json({ error: "unknown scene" });
    if (!hit.scene.knx?.ga)
      return res.status(400).json({ error: "geen KNX-scene" });
    try {
      const parsed = z
        .object({
          members: z.array(z.string().min(1).max(80)).max(64).optional(),
          name: z.string().min(1).max(80).optional()
        })
        .safeParse(req.body ?? {});
      if (!parsed.success)
        return res.status(400).json({ error: "bad store", issues: parsed.error.issues });
      await storeKnxScene(hit.scene, bus, parsed.data.members, parsed.data.name);
      ws.broadcastConfigChanged(getConfigVersion());
      res.json({ ok: true, sceneId: hit.scene.id });
    } catch (err) {
      logger.warn({ err, id: hit.scene.id }, "knx scene store failed");
      res.status(500).json({ error: (err as Error).message });
    }
  });

  r.delete("/rooms/:roomId/scenes/:id", requireAuth, (req: AuthedRequest, res) => {
    if (!canLearnKnxScenes(req))
      return res.status(403).json({ error: "scene inlezen niet toegestaan" });
    const room = findRoom(getConfig(), req.params.roomId);
    if (!room) return res.status(404).json({ error: "unknown room" });
    try {
      forgetKnxRoomScene(room.id, req.params.id);
      ws.broadcastConfigChanged(getConfigVersion());
      res.json({ ok: true });
    } catch (err) {
      const msg = (err as Error).message;
      if (msg === "unknown knx scene")
        return res.status(404).json({ error: msg });
      logger.warn({ err, id: req.params.id }, "knx scene forget failed");
      res.status(500).json({ error: msg });
    }
  });

  r.put("/scenes", requireAuth, (req: AuthedRequest, res) => {
    if (!canEditScenes(req))
      return res.status(403).json({ error: "scene editing not allowed" });
    const parsed = z.object({ scenes: z.array(SceneSchema).max(32) }).safeParse(req.body);
    if (!parsed.success)
      return res.status(400).json({ error: "bad scenes", issues: parsed.error.issues });
    const cfg = getConfig();
    const u = currentUser(req);
    for (const scene of parsed.data.scenes as Scene[]) {
      const deny = scenePayloadAllowed(u, req.user?.role, cfg, scene);
      if (deny) return res.status(403).json({ error: deny });
    }
    updateConfig((draft) => {
      const incoming = parsed.data.scenes as Scene[];
      const list = u?.access?.scenes;
      if (
        isStaffRole(req.user?.role) ||
        isStaffRole(u?.role) ||
        list === undefined ||
        list === "*"
      ) {
        draft.scenes = incoming;
        return;
      }
      const allowed = new Set(list);
      const existing = draft.scenes ?? [];
      const hidden = existing.filter((s) => !allowed.has(s.id));
      const existingIds = new Set(existing.map((s) => s.id));
      const visibleOrNew = incoming.filter(
        (s) => allowed.has(s.id) || !existingIds.has(s.id)
      );
      draft.scenes = [...visibleOrNew, ...hidden];
    });
    res.json({ ok: true, count: parsed.data.scenes.length });
  });

  r.put("/rooms/:roomId/scenes", requireAuth, (req: AuthedRequest, res) => {
    if (!canEditScenes(req))
      return res.status(403).json({ error: "scene editing not allowed" });
    const room = findRoom(getConfig(), req.params.roomId);
    if (!room) return res.status(404).json({ error: "unknown room" });

    // Enforce room-level ACL so a user can only edit rooms they can see.
    const scrubbed = publicConfig(getConfig(), req.user!.role, req.user!.sub);
    const visible = scrubbed.floors.some((f) =>
      f.rooms.some((r) => r.id === room.id)
    );
    if (!visible) return res.status(403).json({ error: "room not allowed" });

    const parsed = z
      .object({ scenes: z.array(SceneSchema).max(24) })
      .safeParse(req.body);
    if (!parsed.success)
      return res.status(400).json({ error: "bad scenes", issues: parsed.error.issues });

    const cfg = getConfig();
    const u = currentUser(req);
    for (const scene of parsed.data.scenes as Scene[]) {
      const deny = scenePayloadAllowed(u, req.user?.role, cfg, scene);
      if (deny) return res.status(403).json({ error: deny });
    }

    updateConfig((draft) => {
      for (const f of draft.floors) {
        for (const r of f.rooms) {
          if (r.id === room.id) r.scenes = parsed.data.scenes as Scene[];
        }
      }
    });
    res.json({ ok: true, count: parsed.data.scenes.length });
  });

  /* ---------------------------- Schedules ---------------------------- */
  // Time / astro schedules. Any authed user can see & toggle their own,
  // but mutating the config requires the scene-edit permission (same
  // privilege model — customers manage their own automations).

  const HHMM = /^(?:[01]\d|2[0-3]):[0-5]\d$/;
  const WeekdayMaskSchema = z
    .array(z.boolean())
    .length(7) as unknown as z.ZodType<[
      boolean, boolean, boolean, boolean, boolean, boolean, boolean
    ]>;

  const GuardSchema = z.discriminatedUnion("kind", [
    z.object({ kind: z.literal("time"), time: z.string().regex(HHMM) }),
    z.object({
      kind: z.literal("astro"),
      event: z.enum(["sunrise", "sunset"]),
      offsetMin: z.number().int().min(-720).max(720).optional()
    })
  ]);

  const TriggerSchema = z.discriminatedUnion("kind", [
    z.object({
      kind: z.literal("time"),
      time: z.string().regex(HHMM),
      days: WeekdayMaskSchema
    }),
    z.object({
      kind: z.literal("astro"),
      event: z.enum(["sunrise", "sunset"]),
      offsetMin: z.number().int().min(-720).max(720).optional(),
      days: WeekdayMaskSchema,
      notBefore: GuardSchema.optional(),
      notAfter: GuardSchema.optional()
    })
  ]);

  const ActionSchema = z.discriminatedUnion("kind", [
    z.object({
      kind: z.literal("scene"),
      sceneId: z.string().min(1).max(64),
      steps: z
        .array(
          z.object({
            sceneId: z.string().min(1).max(64),
            delayMs: z.number().int().min(0).max(1_800_000).optional()
          })
        )
        .min(1)
        .max(32)
        .optional()
    }),
    z.object({
      kind: z.literal("actions"),
      actions: z.array(SceneActionSchema).min(1).max(1024)
    })
  ]);

  const ConditionSchema = z.discriminatedUnion("kind", [
    z.object({
      kind: z.literal("device"),
      deviceId: z.string().min(1).max(64),
      actions: z.array(SceneActionSchema).min(1).max(8)
    }),
    z.object({
      kind: z.literal("logic"),
      deviceId: z.string().min(1).max(64),
      buttonId: z.string().min(1).max(64),
      equals: z.boolean()
    })
  ]);

  const ScheduleSchema = z.object({
    id: z.string().min(1).max(64),
    name: z.string().min(1).max(60),
    enabled: z.boolean(),
    trigger: TriggerSchema,
    action: ActionSchema,
    /** Einde actief venster; start = trigger. Nodig voor catch-up. */
    activeUntil: GuardSchema.optional(),
    /** Bij enabled false→true: vuur meteen als nu in venster. */
    catchUpOnEnable: z.boolean().optional(),
    conditions: z.array(ConditionSchema).max(16).optional(),
    lastRun: z.string().datetime().optional()
  });

  r.get("/schedules", requireAuth, (_req, res) => {
    res.json({ schedules: getConfig().schedules ?? [] });
  });

  r.put("/schedules", requireAuth, (req: AuthedRequest, res) => {
    if (!canEditScenes(req))
      return res.status(403).json({ error: "schedule editing not allowed" });
    const parsed = z
      .object({ schedules: z.array(ScheduleSchema).max(64) })
      .safeParse(req.body);
    if (!parsed.success)
      return res
        .status(400)
        .json({ error: "bad schedules", issues: parsed.error.issues });
    const cfg = getConfig();
    for (const sch of parsed.data.schedules as Schedule[]) {
      const deny = schedulePayloadAllowed(req, cfg, sch);
      if (deny) return res.status(403).json({ error: deny });
    }
    updateConfig((draft) => {
      draft.schedules = parsed.data.schedules as Schedule[];
    });
    scheduler.reschedule();
    logicReschedule();
    res.json({ ok: true, count: parsed.data.schedules.length });
  });

  r.post(
    "/schedules/:id/run",
    requireAuth,
    async (req: AuthedRequest, res) => {
      if (!canEditScenes(req))
        return res.status(403).json({ error: "not allowed" });
      const cfg = getConfig();
      const sch = (cfg.schedules ?? []).find((s) => s.id === req.params.id);
      if (!sch) return res.status(404).json({ error: "unknown schedule" });
      const deny = schedulePayloadAllowed(req, cfg, sch);
      if (deny) return res.status(403).json({ error: deny });
      try {
        await scheduler.runNow(req.params.id);
        res.json({ ok: true });
      } catch (err) {
        res.status(400).json({ error: (err as Error).message });
      }
    }
  );

  /* ------------------------------ Debug ------------------------------ */
  // Admin-only. Synthesises a doorbell ring for local testing without
  // needing the physical button. Only enabled outside production.

  if (process.env.NODE_ENV !== "production") {
    r.post(
      "/debug/ring/:id",
      requireAuth,
      requireInstaller,
      (req: AuthedRequest, res) => {
        const ic = collectIntercoms(getConfig()).find(
          (i) => i.id === req.params.id
        );
        if (!ic) return res.status(404).json({ error: "unknown intercom" });
        ws.broadcastIntercomRing(ic.id);
        logger.info(
          { by: req.user?.username, id: ic.id },
          "synthetic ring fired"
        );
        res.json({ ok: true, id: ic.id, name: ic.name });
      }
    );
  }

  /* ------------------------------ State ------------------------------ */

  r.get("/state", requireAuth, (req: AuthedRequest, res) => {
    const u = currentUser(req);
    res.json({
      states: filterStatesForUser(bus.getAll(), u, req.user?.role),
      hvacLocks: hvacSwitchLock.getAll(),
      fireplaceVirtual: fireplaceVirtual.getAll(),
      wtwLogics: wtwRuntime.getAll(),
      energy: energyRuntime.getSnapshot(),
      lutronZones: lutron.zoneSnapshot()
    });
  });

  r.get("/state/:ga", requireAuth, (req: AuthedRequest, res) => {
    const s = bus.getState(req.params.ga);
    if (!s) return res.status(404).json({ error: "unknown GA" });
    const filtered = filterStatesForUser([s], currentUser(req), req.user?.role);
    if (filtered.length === 0) return res.status(404).json({ error: "unknown GA" });
    res.json(s);
  });

  // ── Logs / grafieken ──────────────────────────────────────────────────
  // List available logs (one per thermostat + installer-defined custom logs).
  r.get("/logs", requireAuth, (req: AuthedRequest, res) => {
    const cfg = getConfig();
    res.json({ logs: viewerLogDefs(cfg, currentUser(req), req.user?.role) });
  });

  // Historical, downsampled series for a single log within [from, to].
  r.get("/logs/:id/history", requireAuth, (req: AuthedRequest, res) => {
    const cfg = getConfig();
    const def = findLogDef(cfg, req.params.id);
    if (!def || !viewerCanSeeLog(cfg, def.id, currentUser(req), req.user?.role)) {
      return res.status(404).json({ error: "unknown log" });
    }

    const now = Date.now();
    const to = parseTs(req.query.to, now);
    const from = parseTs(req.query.from, now - 24 * 60 * 60 * 1000);
    const maxPoints = parseIntRange(req.query.maxPoints, 500, 50, 2000);
    if (from >= to) {
      return res.status(400).json({ error: "from must be before to" });
    }

    const gas = [...new Set(def.series.map((s) => s.ga))];
    const data = logStore.query(gas, from, to, maxPoints);
    res.json({
      id: def.id,
      name: def.name,
      kind: def.kind,
      from,
      to,
      series: def.series.map((s) => ({
        ga: s.ga,
        label: s.label,
        unit: s.unit ?? null,
        role: s.role ?? null,
        points: (data[s.ga] ?? []).map((p) => [p.ts, p.value])
      }))
    });
  });

  r.post("/command", requireAuth, async (req: AuthedRequest, res) => {
    const parsed = CommandSchema.safeParse(req.body);
    if (!parsed.success) {
      return res
        .status(400)
        .json({ error: "invalid command", details: parsed.error.issues });
    }
    const deviceId =
      "deviceId" in parsed.data ? parsed.data.deviceId : undefined;
    if (typeof deviceId === "string") {
      const u = currentUser(req);
      if (!userMayUseDevice(u, req.user?.role, getConfig(), deviceId)) {
        return res.status(403).json({ error: "geen toegang tot dit apparaat" });
      }
    }
    try {
      await dispatch(parsed.data, getConfig(), bus, media, lutron);
      res.json({ ok: true });
    } catch (err) {
      logger.warn({ err, cmd: parsed.data }, "command dispatch failed");
      res.status(400).json({ error: (err as Error).message });
    }
  });

  /* ------------------------------- Media ------------------------------- */

  r.get("/media", requireAuth, (_req, res) => {
    res.json({ states: media.getAll() });
  });

  r.get("/media/:id", requireAuth, (req, res) => {
    const s = media.get(req.params.id);
    if (!s) return res.status(404).json({ error: "unknown media device" });
    res.json(s);
  });

  /** Search the services linked on a player (Sonos favourites/library,
   *  Bluesound's linked BluOS services). Body: { deviceId, query }. */
  r.post("/media/search", requireAuth, async (req, res) => {
    const body = req.body as { deviceId?: unknown; query?: unknown };
    const deviceId = typeof body?.deviceId === "string" ? body.deviceId : "";
    const query = typeof body?.query === "string" ? body.query : "";
    if (!deviceId || !query.trim()) {
      return res.status(400).json({ error: "deviceId and query required" });
    }
    try {
      const { sections, needsSpotifyAuth } = await media.search(deviceId, query);
      res.json({ sections, needsSpotifyAuth });
    } catch (err) {
      logger.warn({ err, deviceId }, "media search failed");
      res.status(400).json({ error: (err as Error).message });
    }
  });

  /* ----------------------------- Spotify ------------------------------- */

  /** Best-effort public base URL of this backend, used to derive the Spotify
   *  redirect URI when the installer didn't set one explicitly. */
  const spotifyServerBase = (req: { protocol: string; get(h: string): string | undefined }) => {
    const env = (process.env.PUBLIC_API_BASE ?? "").trim().replace(/\/+$/, "");
    const fromReq = `${req.protocol}://${req.get("host") ?? ""}`.replace(/\/+$/, "");
    if (fromReq && !spotify.isLoopbackUrl(fromReq)) return fromReq;
    if (env && !spotify.isLoopbackUrl(env)) return env;
    return fromReq;
  };

  /** Connection status — the app shows "verbonden als ...", the redirect URI
   *  to paste into the Spotify dashboard, and decides whether to offer search. */
  r.get("/media/spotify/status", requireAuth, (req, res) => {
    const status = spotify.getStatus();
    const suggestedRedirectUri = spotify.resolveRedirectUri(spotifyServerBase(req));
    const tlsCheckUrl = suggestedRedirectUri.startsWith("https:")
      ? suggestedRedirectUri.replace(/\/callback$/, "/tls-ok")
      : undefined;
    res.json({
      ...status,
      suggestedRedirectUri,
      tlsCheckUrl
    });
  });

  /** Save the OAuth app credentials entered in the app (no server restart). */
  r.post("/media/spotify/config", requireAuth, requireStaff, (req, res) => {
    const body = req.body as {
      clientId?: unknown;
      clientSecret?: unknown;
      redirectUri?: unknown;
    };
    const clientId = typeof body?.clientId === "string" ? body.clientId.trim() : "";
    const clientSecret =
      typeof body?.clientSecret === "string" ? body.clientSecret.trim() : "";
    if (!clientId || !clientSecret) {
      return res.status(400).json({ error: "clientId en clientSecret zijn verplicht" });
    }
    const redirectUri = spotify.resolveRedirectUri(spotifyServerBase(req));
    spotify.saveAppCredentials({ clientId, clientSecret, redirectUri });
    res.json(spotify.getStatus());
  });

  /** Returns the Spotify authorize URL for the app to open in a browser.
   *  A short-lived state guards the callback against CSRF. */
  r.get("/media/spotify/login", requireAuth, (req, res) => {
    if (!spotify.isConfigured()) {
      return res.status(400).json({
        error:
          "Spotify is nog niet ingesteld. Vul eerst de Client ID en Secret in."
      });
    }
    const state = randomUUID();
    spotifyAuthStates.set(state, Date.now() + SPOTIFY_STATE_TTL_MS);
    res.json({ url: spotify.buildAuthUrl(state, spotifyServerBase(req)) });
  });

  /** Unauthenticated: open this over HTTPS once so the browser trusts the
   *  self-signed cert before Spotify redirects here. */
  r.get("/media/spotify/tls-ok", (_req, res) => {
    res.type("html").send(`<!doctype html><html lang="nl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Spotify</title>
<style>body{font-family:system-ui,sans-serif;background:#121212;color:#fff;
display:flex;align-items:center;justify-content:center;height:100vh;margin:0;text-align:center}
.card{max-width:420px;padding:2rem}h1{font-size:1.25rem;margin:0 0 .75rem}
p{color:#b3b3b3;margin:0}</style></head>
<body><div class="card"><h1>Certificaat OK</h1>
<p>Je kunt dit venster sluiten en in de app op Verbind Spotify tikken.</p>
</div></body></html>`);
  });

  /** Spotify redirects the browser here after login. No app auth header is
   *  present (it's a browser redirect), so we rely on the `state` value. */
  r.get("/media/spotify/callback", async (req, res) => {
    const home = httpAppHome(req);
    const usedRedirect = `${req.protocol}://${req.get("host") ?? ""}/api/media/spotify/callback`;
    const code = typeof req.query["code"] === "string" ? req.query["code"] : "";
    const state = typeof req.query["state"] === "string" ? req.query["state"] : "";
    const err = typeof req.query["error"] === "string" ? req.query["error"] : "";
    if (err) {
      return res.status(400).send(spotifyResultPage(`Spotify-login geannuleerd: ${err}`, home));
    }
    if (!code || !state) {
      return res.status(400).send(spotifyResultPage("Ongeldige of verlopen login-poging.", home));
    }
    const nonce = spotify.parseOauthNonce(state);
    pruneSpotifyStates();
    const expiry = spotifyAuthStates.get(nonce);
    if (expiry === undefined || expiry <= Date.now()) {
      spotifyAuthStates.delete(nonce);
      return res.status(400).send(spotifyResultPage("Ongeldige of verlopen login-poging.", home));
    }
    spotifyAuthStates.delete(nonce);
    try {
      await spotify.exchangeCode(code, usedRedirect);
      res.send(
        spotifyResultPage(
          "Spotify is verbonden. Je wordt teruggestuurd naar de app.",
          home,
          true
        )
      );
    } catch (e) {
      logger.warn({ err: e }, "spotify callback failed");
      res.status(400).send(
        spotifyResultPage("Verbinden met Spotify is mislukt. Probeer het opnieuw.", home)
      );
    }
  });

  /** Finish OAuth when the browser could not reach 127.0.0.1 (LAN install).
   *  The user pastes the callback URL from the address bar. */
  r.post("/media/spotify/finish", requireAuth, async (req, res) => {
    const body = req.body as { url?: unknown; code?: unknown; state?: unknown };
    let code = typeof body?.code === "string" ? body.code.trim() : "";
    let state = typeof body?.state === "string" ? body.state.trim() : "";
    let urlRaw = typeof body?.url === "string" ? body.url.trim() : "";
    if (urlRaw && !/^[a-z][a-z0-9+.-]*:/i.test(urlRaw)) {
      urlRaw = `http://${urlRaw}`;
    }
    if (urlRaw && (!code || !state)) {
      try {
        const u = new URL(urlRaw);
        code = code || u.searchParams.get("code") || "";
        state = state || u.searchParams.get("state") || "";
        const err = u.searchParams.get("error");
        if (err) {
          return res.status(400).json({ error: `Spotify-login geannuleerd: ${err}` });
        }
      } catch {
        return res.status(400).json({ error: "Ongeldige callback-URL" });
      }
    }
    if (!code || !state) {
      return res.status(400).json({ error: "Ongeldige of verlopen login-poging." });
    }
    const nonce = spotify.parseOauthNonce(state);
    pruneSpotifyStates();
    const finishExpiry = spotifyAuthStates.get(nonce);
    if (finishExpiry === undefined || finishExpiry <= Date.now()) {
      spotifyAuthStates.delete(nonce);
      return res.status(400).json({ error: "Ongeldige of verlopen login-poging." });
    }
    spotifyAuthStates.delete(nonce);
    try {
      await spotify.exchangeCode(code);
      res.json(spotify.getStatus());
    } catch (e) {
      logger.warn({ err: e }, "spotify finish failed");
      res.status(400).json({ error: "Verbinden met Spotify is mislukt. Probeer het opnieuw." });
    }
  });

  /** Disconnect the Spotify account. */
  r.post("/media/spotify/disconnect", requireAuth, (_req, res) => {
    spotify.disconnect();
    res.json({ ok: true });
  });

  return r;
}

/* ------------------------------- helpers ----------------------------- */

function mayUseOverviewCamera(
  req: AuthedRequest,
  d: CameraDevice | IntercomDevice
): boolean {
  const u = currentUser(req);
  if (!u) return isStaffRole(req.user?.role);
  if (isStaffRole(u.role)) return true;
  if (d.type === "camera") {
    if (!houseFunctionAllowed(u.access, "cameras")) return false;
    return userMayUseDevice(u, req.user?.role, getConfig(), d.id);
  }
  if (!intercomListedAsCamera(d)) return false;
  if (!aclAllows(u.access?.devices, d.id)) return false;
  return (
    houseFunctionAllowed(u.access, "cameras") || canViewIntercom(req, d.id)
  );
}

function overviewCameraForReq(
  req: AuthedRequest
): CameraDevice | IntercomDevice | undefined {
  const cam = findOverviewCamera(getConfig(), req.params.id);
  if (!cam || !mayUseOverviewCamera(req, cam)) return undefined;
  return cam;
}

async function proxySnapshot(
  req: import("express").Request,
  res: import("express").Response,
  kind: "camera" | "intercom",
  mediaBase: string
) {
  const cfg = getConfig();
  let target: CameraDevice | IntercomDevice | undefined;
  let resolvedKind: "camera" | "intercom" = kind;
  if (kind === "camera") {
    target = collectCameras(cfg).find((c) => c.id === req.params.id);
    if (!target) {
      target = collectListedIntercoms(cfg).find((i) => i.id === req.params.id);
      resolvedKind = "intercom";
    }
    if (
      target &&
      !mayUseOverviewCamera(req as AuthedRequest, target)
    ) {
      return res.status(404).end();
    }
  } else {
    target = collectIntercoms(cfg).find((i) => i.id === req.params.id);
  }
  if (!target) return res.status(404).end();

  const cacheKey = `${resolvedKind}:${target.id}`;
  const cached = snapshotCache.get(cacheKey);
  const now = Date.now();

  // Stale-while-revalidate: return the last good frame immediately, refresh in background.
  if (serveSnapshotFromCache(res, cacheKey, cached, now)) {
    triggerBackgroundSnapshotRefresh(resolvedKind, target, mediaBase, cached, now);
    return;
  }

  const buf = await refreshSnapshotCache(resolvedKind, target, mediaBase);
  if (buf) {
    res.setHeader("content-type", "image/jpeg");
    res.setHeader("cache-control", "public, max-age=2");
    return res.end(buf);
  }

  return res.status(502).json({ error: "snapshot unavailable" });
}

async function forwardSignalling(
  req: import("express").Request,
  res: import("express").Response,
  streamPath: string,
  mediaBase: string
) {
  try {
    const url = `${mediaBase}/api/webrtc?src=${encodeURIComponent(streamPath)}`;
    const upstream = await fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(req.body)
    });
    const text = await upstream.text();
    res
      .status(upstream.status)
      .setHeader(
        "content-type",
        upstream.headers.get("content-type") ?? "application/json"
      )
      .send(text);
  } catch (err) {
    logger.warn({ err }, "webrtc signalling failed");
    res.status(502).json({ error: "signalling failed" });
  }
}

/** SPS en IDR zitten aan het begin van een startbaar segment. */
const HLS_START_PROBE_BYTES = 512 * 1024;

async function fetchHlsStartProbe(url: string): Promise<Buffer | null> {
  try {
    const seg = await fetch(url, { signal: AbortSignal.timeout(3_000) });
    if (!seg.ok || !seg.body) return null;
    const reader = seg.body.getReader();
    const chunks: Buffer[] = [];
    let total = 0;
    while (total < HLS_START_PROBE_BYTES) {
      const { done, value } = await reader.read();
      if (done) break;
      chunks.push(Buffer.from(value));
      total += value.byteLength;
    }
    await reader.cancel().catch(() => undefined);
    return chunks.length ? Buffer.concat(chunks) : null;
  } catch {
    return null;
  }
}

/** Nieuwe weergave: de speler haalt eerst de master. Daarna alleen nog playlist-verversingen. */
const hlsAwaitingStart = new Map<string, number>();
const hlsPlaylistSeen = new Map<string, number>();

function hlsPlaybackKey(req: AuthedRequest, kind: string, id: string): string {
  return `${req.user?.sid ?? req.user?.sub ?? "anon"}:${kind}:${id}`;
}

function noteHlsMasterOpened(playback: string): void {
  hlsAwaitingStart.set(playback, Date.now());
}

function shouldPrimeHlsStart(playback: string | undefined): boolean {
  if (!playback) return true;
  const opened = hlsAwaitingStart.get(playback);
  if (opened && Date.now() - opened < 30_000) {
    hlsAwaitingStart.delete(playback);
    return true;
  }
  const last = hlsPlaylistSeen.get(playback);
  return last == null || Date.now() - last > 4_000;
}

/**
 * Een media-playlist die de speler krijgt, begint bij een segment met keyframe.
 * Een master-playlist blijft ongewijzigd; de media-playlist daaronder wordt
 * bij het ophalen geprimed. Een verversing tijdens dezelfde weergave niet.
 */
async function primeServedPlaylist(
  playlistUrl: string,
  body: string,
  playback?: string
): Promise<string> {
  if (!isMediaPlaylist(body)) return body;
  const prime = shouldPrimeHlsStart(playback);
  if (playback) hlsPlaylistSeen.set(playback, Date.now());
  if (!prime) return body;
  return primeHlsPlaylist(playlistUrl, body, fetchHlsStartProbe);
}

async function proxyHlsBody(
  res: import("express").Response,
  upstreamUrl: string,
  camId: string,
  clientBase: string,
  apiKind: "cameras" | "intercoms" = "cameras",
  playback?: string
) {
  const upstream = await fetch(upstreamUrl, {
    signal: AbortSignal.timeout(15_000)
  });
  if (!upstream.ok) {
    res.status(upstream.status).end();
    return;
  }
  const buf = Buffer.from(await upstream.arrayBuffer());
  const ct = upstream.headers.get("content-type") ?? "";
  const head = buf.subarray(0, 7).toString("utf8");
  if (head === "#EXTM3U" || ct.includes("mpegurl") || ct.includes("m3u8")) {
    // Safari begint niet zonder SPS+IDR. De eerste playlist van een sessie
    // wacht daarop; latere verversingen gaan meteen door.
    const playlist = await primeServedPlaylist(
      upstreamUrl,
      buf.toString("utf8"),
      playback
    );
    res.setHeader("content-type", "application/vnd.apple.mpegurl");
    res.setHeader("cache-control", "no-store");
    res.send(
      rewriteHlsPlaylist(
        playlist,
        camId,
        clientBase,
        upstreamUrl,
        apiKind
      )
    );
    return;
  }
  if (ct) res.setHeader("content-type", ct);
  const cc = upstream.headers.get("cache-control");
  if (cc) res.setHeader("cache-control", cc);
  res.end(buf);
}
