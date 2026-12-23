import dotenv from "dotenv";
dotenv.config({ quiet: true });
import http from "node:http";
import https from "node:https";
import path from "node:path";
import fs from "node:fs";
import express from "express";
import cors from "cors";
import { logger } from "./logger";
import { collectAllGAs, getConfig, loadConfig } from "./config";
import { KnxBus } from "./knxBus";
import { buildRouter } from "./routes";
import { LogStore } from "./logStore";
import { startLogSampler } from "./logSampler";
import { startScheduler } from "./scheduler";
import { startKnxClock } from "./knxClock";
import {
  setLogicConfigChangedNotify,
  startLogicRuntime
} from "./logicRuntime";
import { attachWebSocket } from "./ws";
import { cameraPath, collectCameras, collectIntercoms, writeGo2rtcConfig } from "./cameras";
import { startCameraSnapshotWarmer } from "./cameraSnapshot";
import { startHlsWarmKeeper } from "./hlsWarm";
import { syncGo2rtcProcessAfterConfigWritten } from "./go2rtcSpawn";
import { startSatelService } from "./satelBridge";
import { MediaManager } from "./media/manager";
import { attachMediaKnxBridge } from "./media/knxBridge";
import { LutronIntegrationManager } from "./lutron/manager";
import { attachWtwRuntime } from "./wtwRuntime";
import { attachKnxAlarm } from "./knxAlarm";
import { attachMeldingNotify } from "./meldingNotify";
import { attachEnergyRuntime } from "./energy/runtime";
import {
  getConnectivitySnapshot,
  logStartupConnectivityReport
} from "./startupConnectivity";
import { appVersionInfo } from "./version";
import { releaseStuckRemoteEnroll } from "./remoteEnroll";
import { remoteGate } from "./remoteGate";
import {
  setVoipBus,
  setVoipHub,
  startVoipAmiWatch,
  syncVoipFromConfig
} from "./voip/manager";

function main() {
  releaseStuckRemoteEnroll();
  const cfg = loadConfig();
  let go2rtcYaml: string | null = null;
  try {
    go2rtcYaml = writeGo2rtcConfig(cfg);
  } catch (err) {
    logger.warn({ err }, "go2rtc-config schrijven mislukt - backend start verder zonder");
  }
  syncGo2rtcProcessAfterConfigWritten(go2rtcYaml);
  startSatelService();

  const knxEnabled = cfg.knx !== undefined && cfg.knx.enabled !== false;
  const host = process.env.KNX_GATEWAY_HOST ?? cfg.knx?.gateway?.host ?? "127.0.0.1";
  const port = Number(process.env.KNX_GATEWAY_PORT ?? cfg.knx?.gateway?.port ?? 3671);

  const bus = new KnxBus(host, port, cfg.knx?.physicalAddress, !knxEnabled);

  const app = express();
  const corsOrigins = (process.env.CORS_ORIGINS ?? "")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  app.use(
    cors({
      origin: (origin, cb) => {
        // Same-origin / native apps sturen geen Origin.
        if (!origin) return cb(null, true);
        if (corsOrigins.length === 0) {
          // Dev/default: reflect request origin (credentials-safe).
          return cb(null, true);
        }
        if (corsOrigins.includes(origin) || corsOrigins.includes("*")) {
          return cb(null, true);
        }
        return cb(new Error("CORS origin niet toegestaan"));
      },
      credentials: true
    })
  );
  app.use(express.json({ limit: "10mb" }));

  // ── Serve Flutter web build ────────────────────────────────────────────────
  // WEB_ROOT: absolute path in Docker (/app/web). Dev default: ../app/build/web.
  const webBuildDir = (process.env.WEB_ROOT?.trim() ||
    path.join(process.cwd(), "..", "app", "build", "web")).replace(/\/+$/, "");
  const webIndexHtml = path.join(webBuildDir, "index.html");

  // Cloud-adres: geen app en geen wachtwoord-login zonder koppellink.
  // LAN (TCP-peer in het huis) gaat hier ongemoeid door.
  app.use(remoteGate);

  // Koppellink (`/pair?code=...`) in een browser: de web-app gebruikt
  // hash-routes, dus doorsturen. Met de native app geïnstalleerd komt dit
  // verzoek nooit aan: het OS opent de app via App Links / Universal Links.
  // `ticket` blijft uit de adresbalk; de cookie is dan al gezet.
  app.get("/pair", (req, res) => {
    const q = new URLSearchParams();
    for (const [k, v] of Object.entries(req.query)) {
      if (k === "ticket" || typeof v !== "string") continue;
      q.set(k, v);
    }
    const s = q.toString();
    res.setHeader("Cache-Control", "no-store");
    res.redirect(302, `/#/pair${s ? `?${s}` : ""}`);
  });

  if (fs.existsSync(webBuildDir)) {
    const webNoCache = new Set([
      "index.html",
      "main.dart.js",
      "flutter_bootstrap.js",
      "flutter_service_worker.js",
      "version.json",
    ]);
    const devMode = process.env.NODE_ENV !== "production";
    app.use(
      express.static(webBuildDir, {
        setHeaders(res, filePath) {
          if (devMode || webNoCache.has(path.basename(filePath))) {
            res.setHeader("Cache-Control", "no-cache, must-revalidate");
          }
        },
      })
    );
    if (devMode) {
      const webMainJs = path.join(webBuildDir, "main.dart.js");
      if (fs.existsSync(webMainJs)) {
        const buildMtime = fs.statSync(webMainJs).mtimeMs;
        const libDir = path.join(process.cwd(), "..", "app", "lib");
        let newestSource = 0;
        const walk = (dir: string) => {
          for (const name of fs.readdirSync(dir)) {
            const full = path.join(dir, name);
            const st = fs.statSync(full);
            if (st.isDirectory()) walk(full);
            else if (name.endsWith(".dart") && st.mtimeMs > newestSource) {
              newestSource = st.mtimeMs;
            }
          }
        };
        if (fs.existsSync(libDir)) walk(libDir);
        if (newestSource > buildMtime) {
          logger.warn(
            {
              buildAge: new Date(buildMtime).toISOString(),
              sourceAge: new Date(newestSource).toISOString(),
            },
            "Flutter web build is ouder dan broncode — telefoon/PWA ziet nog oude UI. Voer uit: npm run refresh:phone"
          );
        }
      }
    }
    logger.info(
      { dir: webBuildDir, appVersion: appVersionInfo.version },
      "Flutter web build wordt geserveerd"
    );
  } else {
    app.get("/", (_req, res) => {
      res
        .type("html")
        .send(
          `<!DOCTYPE html><html lang="nl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Archie OS</title>
<style>body{font-family:system-ui;max-width:36rem;margin:2rem auto;padding:0 1rem;line-height:1.6}</style>
</head><body>
<h2>Archie OS — API actief</h2>
<p>De Flutter-app is nog niet gebouwd. Voer het volgende uit om de web-app klaar te maken:</p>
<pre style="background:#f4f4f4;padding:1rem;border-radius:6px">npm run build:web</pre>
<p>Daarna is de app beschikbaar op <strong>http://&lt;server&gt;:4000/</strong></p>
</body></html>`
        );
    });
  }

  const media = new MediaManager();
  media.rebuild(cfg);
  media.start();
  attachMediaKnxBridge(bus, media);
  attachWtwRuntime(bus);
  attachKnxAlarm(bus);
  attachMeldingNotify(bus);

  void bus
    .connect(collectAllGAs(cfg))
    .then(() => {
      logger.info({ host, port }, "KNX-gateway verbonden.");
    })
    .catch((err: unknown) => {
      logger.error(
        { err, host, port },
        "KNX-gateway niet bereikbaar; bus blijft offline. API en overige diensten draaien wel."
      );
    });

  const lutron = new LutronIntegrationManager(bus);
  lutron.rebuild(cfg);

  const logStore = new LogStore();
  attachEnergyRuntime(bus, logStore);
  const logSampler = startLogSampler(bus, logStore);

  const server = http.createServer(app);
  const wsHub = attachWebSocket(server, bus, media);
  wsHub.setLutronZones(() => lutron.zoneSnapshot());
  lutron.onZone = (zone) => wsHub.broadcastLutronZone(zone);
  setVoipHub(wsHub);
  setVoipBus(bus);
  void syncVoipFromConfig(cfg).catch((err) => {
    logger.warn({ err }, "VoIP/Asterisk-sync bij start mislukt");
  });
  startVoipAmiWatch();
  const scheduler = startScheduler(bus, media);
  const knxClock = startKnxClock(bus);
  const logic = startLogicRuntime(bus, media);
  setLogicConfigChangedNotify((version) => {
    wsHub.broadcastConfigChanged(version);
  });
  app.use(
    "/api",
    buildRouter(bus, wsHub, scheduler, media, lutron, logStore, logSampler)
  );

  if (fs.existsSync(webIndexHtml)) {
    app.get("*", (_req, res) => {
      res.setHeader("Cache-Control", "no-cache, must-revalidate");
      res.sendFile(webIndexHtml);
    });
  }

  const listenPort = Number(process.env.PORT ?? 4000);
  const mediaBase = () =>
    (process.env.MEDIA_BASE_URL ?? "http://localhost:1984").replace(/\/+$/, "");
  // getConfig, niet loadConfig: opnieuw van schijf lezen hoogt configVersion
  // elke seconde op en laat installer-Opslaan daarna op 409 stuklopen.
  const stopSnapshotWarmer = startCameraSnapshotWarmer(getConfig, mediaBase);
  const stopHlsWarmKeeper = startHlsWarmKeeper(mediaBase, () => {
    const cfg = getConfig();
    return [
      ...collectCameras(cfg).map((d) => cameraPath(d)),
      ...collectIntercoms(cfg).map((d) => cameraPath(d))
    ];
  });
  void stopSnapshotWarmer;
  void stopHlsWarmKeeper;

  server.listen(listenPort, () => {
    logger.info({ port: listenPort }, "HTTP + WS server listening");
  });

  const httpsPort = Number(process.env.HTTPS_PORT ?? 0);
  const tlsCert = process.env.TLS_CERT_PATH?.trim();
  const tlsKey = process.env.TLS_KEY_PATH?.trim();
  if (httpsPort > 0 && tlsCert && tlsKey && fs.existsSync(tlsCert) && fs.existsSync(tlsKey)) {
    /** Serving the Flutter SPA on :4443 is a different origin than :4000, so
     *  the JWT is missing and every API call returns "missing token". HTTPS
     *  is only for the Spotify OAuth callback (+ cert check). */
    const httpAppOrigin = (req: http.IncomingMessage): string => {
      const hostHdr = String(req.headers.host ?? "");
      const hostname = hostHdr.replace(/:\d+$/, "").replace(/^\[|\]$/g, "");
      const loopback =
        !hostname ||
        hostname === "127.0.0.1" ||
        hostname === "localhost" ||
        hostname === "::1";
      if (!loopback) return `http://${hostname}:${listenPort}`;
      const env = (process.env.PUBLIC_API_BASE ?? "").replace(/\/+$/, "");
      if (env) {
        try {
          const u = new URL(env.includes("://") ? env : `http://${env}`);
          if (u.hostname && u.hostname !== "127.0.0.1" && u.hostname !== "localhost") {
            return `http://${u.hostname}:${listenPort}`;
          }
        } catch {
          /* ignore */
        }
      }
      return env || `http://127.0.0.1:${listenPort}`;
    };
    const isSpotifyHttpsPath = (url: string): boolean => {
      const pathname = url.split("?")[0];
      return (
        pathname === "/api/media/spotify/callback" ||
        pathname === "/api/media/spotify/tls-ok"
      );
    };
    const httpsServer = https.createServer(
      { cert: fs.readFileSync(tlsCert), key: fs.readFileSync(tlsKey) },
      (req, res) => {
        if (isSpotifyHttpsPath(req.url ?? "/")) {
          app(req, res);
          return;
        }
        res.statusCode = 302;
        res.setHeader("Location", `${httpAppOrigin(req)}/`);
        res.end();
      }
    );
    httpsServer.listen(httpsPort, () => {
      logger.info({ port: httpsPort }, "HTTPS server listening (Spotify OAuth callback)");
    });
  } else {
    logger.warn(
      "HTTPS (Spotify-callback) niet gestart — zet PUBLIC_API_BASE of controleer TLS_CERT_PATH"
    );
  }

  const shutdown = () => {
    knxClock.stop();
    logic.stop();
    media.stop();
    stopSnapshotWarmer();
  };
  process.on("exit", shutdown);
  process.on("SIGTERM", () => { shutdown(); process.exit(0); });
  process.on("SIGINT", () => { shutdown(); process.exit(0); });

  process.on("unhandledRejection", (reason) => {
    logger.error({ reason }, "Unhandled promise rejection — server draait door");
  });

  const reportMs = Number(process.env.STARTUP_CONNECTIVITY_REPORT_MS ?? 5000);
  setTimeout(() => {
    try {
      logStartupConnectivityReport(getConnectivitySnapshot(bus, media, lutron));
    } catch (err) {
      logger.warn({ err }, "Kon startup-connectivityrapport niet maken");
    }
  }, reportMs);
}

try {
  main();
} catch (err) {
  logger.fatal({ err }, "fatal startup error");
  process.exit(1);
}
