import type { Algorithm } from "jsonwebtoken";

/**
 * Enige bron voor JWT / gate HMAC-secret.
 * Placeholders en te korte secrets mogen de server niet starten
 * (behalve node:test, waar een vaste test-secret geldt).
 */
const PLACEHOLDERS = new Set([
  "dev-secret-change-me",
  "change-me-to-a-long-random-string",
  "vervang-door-lange-willekeurige-string"
]);

const MIN_BYTES = 32;
const TEST_SECRET = "archie-os-test-jwt-secret-do-not-use-in-prod!!";

function isWeak(secret: string): boolean {
  if (PLACEHOLDERS.has(secret)) return true;
  if (Buffer.byteLength(secret, "utf8") < MIN_BYTES) return true;
  return false;
}

function resolveSecret(): string {
  const raw = (process.env.JWT_SECRET ?? "").trim();
  if (raw && !isWeak(raw)) return raw;
  if (process.env.NODE_ENV === "test") return TEST_SECRET;
  throw new Error(
    "JWT_SECRET ontbreekt of is te zwak (min. 32 bytes, geen placeholder). " +
      "Zet JWT_SECRET in Docker env of docker/.env."
  );
}

export const JWT_SECRET = resolveSecret();

/** jsonwebtoken verify — alleen HS256. */
export const JWT_VERIFY_OPTS: { algorithms: Algorithm[] } = {
  algorithms: ["HS256"]
};
