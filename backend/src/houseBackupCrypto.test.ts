import assert from "node:assert/strict";
import { test } from "node:test";
import {
  decryptHouseBackup,
  encryptHouseBackup,
  isEncryptedHouseBackup,
  rejectedBackupPassword
} from "./houseBackupCrypto";

test("encrypt/decrypt roundtrip", () => {
  const house = { project: { id: "x", name: "Test" }, floors: [], users: [] };
  const env = encryptHouseBackup(house, "geheime-sleutel-12");
  assert.equal(isEncryptedHouseBackup(env), true);
  assert.ok(!JSON.stringify(env).includes("geheime"));
  const plain = decryptHouseBackup(env, "geheime-sleutel-12");
  assert.deepEqual(JSON.parse(plain), house);
});

test("wrong password fails", () => {
  const env = encryptHouseBackup({ a: 1 }, "geheime-sleutel-12");
  assert.throws(() => decryptHouseBackup(env, "fout-wachtwoord-99"));
});

test("rejectedBackupPassword", () => {
  assert.ok(rejectedBackupPassword("kort"));
  assert.equal(rejectedBackupPassword("langgenoeg1"), null);
});
