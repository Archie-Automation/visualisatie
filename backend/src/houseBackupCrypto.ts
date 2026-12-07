/**
 * Wachtwoord-versleutelde house-backups (AES-256-GCM + scrypt).
 * Het wachtwoord zit nooit in het bestand — alleen bij download/restore in de request.
 */
import { createCipheriv, createDecipheriv, randomBytes, scryptSync } from "node:crypto";

export const HOUSE_BACKUP_FORMAT = "archie-house-backup";
export const HOUSE_BACKUP_VERSION = 1;

const SCRYPT_N = 16384;
const SCRYPT_R = 8;
const SCRYPT_P = 1;
const KEY_LEN = 32;
const SALT_LEN = 16;
const IV_LEN = 12;

export type EncryptedHouseBackup = {
  format: typeof HOUSE_BACKUP_FORMAT;
  v: typeof HOUSE_BACKUP_VERSION;
  kdf: "scrypt";
  N: number;
  r: number;
  p: number;
  salt: string;
  iv: string;
  tag: string;
  ciphertext: string;
};

export function isEncryptedHouseBackup(raw: unknown): raw is EncryptedHouseBackup {
  if (raw == null || typeof raw !== "object" || Array.isArray(raw)) return false;
  const o = raw as Record<string, unknown>;
  return (
    o.format === HOUSE_BACKUP_FORMAT &&
    o.v === HOUSE_BACKUP_VERSION &&
    o.kdf === "scrypt" &&
    typeof o.salt === "string" &&
    typeof o.iv === "string" &&
    typeof o.tag === "string" &&
    typeof o.ciphertext === "string"
  );
}

export function rejectedBackupPassword(password: string): string | null {
  if (password.length < 8) return "Kies minstens 8 tekens voor het backup-wachtwoord.";
  if (password.length > 200) return "Backup-wachtwoord is te lang.";
  return null;
}

function deriveKey(password: string, salt: Buffer, N: number, r: number, p: number): Buffer {
  return scryptSync(password, salt, KEY_LEN, { N, r, p, maxmem: 64 * 1024 * 1024 });
}

/** Versleutel plaintext house.json (UTF-8 string of object). */
export function encryptHouseBackup(
  plaintext: string | object,
  password: string
): EncryptedHouseBackup {
  const bad = rejectedBackupPassword(password);
  if (bad) throw new Error(bad);
  const text =
    typeof plaintext === "string" ? plaintext : JSON.stringify(plaintext);
  const salt = randomBytes(SALT_LEN);
  const iv = randomBytes(IV_LEN);
  const key = deriveKey(password, salt, SCRYPT_N, SCRYPT_R, SCRYPT_P);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  const enc = Buffer.concat([cipher.update(text, "utf8"), cipher.final()]);
  const tag = cipher.getAuthTag();
  return {
    format: HOUSE_BACKUP_FORMAT,
    v: HOUSE_BACKUP_VERSION,
    kdf: "scrypt",
    N: SCRYPT_N,
    r: SCRYPT_R,
    p: SCRYPT_P,
    salt: salt.toString("base64"),
    iv: iv.toString("base64"),
    tag: tag.toString("base64"),
    ciphertext: enc.toString("base64")
  };
}

/** Ontsleutel naar UTF-8 JSON-string. Gooit bij verkeerd wachtwoord / corruptie. */
export function decryptHouseBackup(
  envelope: EncryptedHouseBackup,
  password: string
): string {
  if (!isEncryptedHouseBackup(envelope)) {
    throw new Error("geen versleutelde house-backup");
  }
  if (!password) throw new Error("wachtwoord ontbreekt");
  const salt = Buffer.from(envelope.salt, "base64");
  const iv = Buffer.from(envelope.iv, "base64");
  const tag = Buffer.from(envelope.tag, "base64");
  const ciphertext = Buffer.from(envelope.ciphertext, "base64");
  const N = typeof envelope.N === "number" ? envelope.N : SCRYPT_N;
  const r = typeof envelope.r === "number" ? envelope.r : SCRYPT_R;
  const p = typeof envelope.p === "number" ? envelope.p : SCRYPT_P;
  const key = deriveKey(password, salt, N, r, p);
  const decipher = createDecipheriv("aes-256-gcm", key, iv);
  decipher.setAuthTag(tag);
  try {
    return Buffer.concat([
      decipher.update(ciphertext),
      decipher.final()
    ]).toString("utf8");
  } catch {
    throw new Error("verkeerd wachtwoord of beschadigde backup");
  }
}
