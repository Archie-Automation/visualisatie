import { detectLanInterface } from "../remoteAccess";

/** Hostname/IP that SIP clients should use as registrar. */
export function parseVoipHost(raw: string | undefined | null): string | null {
  const t = (raw ?? "").trim();
  if (!t) return null;
  try {
    const u = new URL(t.includes("://") ? t : `http://${t}`);
    if (u.hostname) return u.hostname.replace(/^\[|\]$/g, "");
  } catch {
    /* ignore */
  }
  const stripped = t.replace(/^\[|\]$/g, "").replace(/:\d+$/, "");
  return stripped || null;
}

export function isLoopbackHost(host: string): boolean {
  const x = host.trim().toLowerCase();
  return x === "localhost" || x === "127.0.0.1" || x === "::1" || x === "[::1]";
}

/** RFC1918 / link-local — veilig om te vervangen na verhuizing. */
export function isPrivateLanIp(host: string): boolean {
  const h = host.trim().toLowerCase();
  if (/^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(h)) return true;
  if (/^192\.168\.\d{1,3}\.\d{1,3}$/.test(h)) return true;
  if (/^172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3}$/.test(h)) return true;
  if (/^169\.254\.\d{1,3}\.\d{1,3}$/.test(h)) return true;
  return false;
}

/**
 * Adres dat deuren en panelen voor SIP gebruiken.
 * Lege voip.host → live LAN-IP.
 * Opgeslagen privé-IP die niet meer bij de NUC past (fabrieksreset + verhuizing
 * of oude backup) → live LAN-IP, zodat clients niet op een dood adres blijven.
 * Hostnames / publieke IPs blijven onaangeroerd.
 */
export function sipAdvertiseHost(cfg: {
  voip?: { host?: string | null };
}): string | null {
  const configured = parseVoipHost(cfg.voip?.host);
  const lan = detectLanInterface()?.address ?? null;
  if (!configured || isLoopbackHost(configured)) return lan;
  if (isPrivateLanIp(configured) && lan && configured !== lan) return lan;
  return configured;
}

/**
 * Schrijf een stale privé-host weg uit house.json zodat factory-reset /
 * verhuizing niet opnieuw vastloopt op het oude IP.
 * True als `voip.host` is gewijzigd.
 */
export function healStaleVoipHost(cfg: {
  voip?: { host?: string | null };
}): boolean {
  if (!cfg.voip) return false;
  const configured = parseVoipHost(cfg.voip.host);
  if (!configured || !isPrivateLanIp(configured)) return false;
  const lan = detectLanInterface()?.address ?? null;
  if (!lan || configured === lan) return false;
  cfg.voip.host = lan;
  return true;
}
