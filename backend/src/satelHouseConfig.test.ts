import assert from "node:assert/strict";
import { test } from "node:test";
import {
  preserveSatelPartitionButtons,
  sanitizeSatelPartitions
} from "./satelHouseConfig";
import type { HouseConfig } from "./types";

test("sanitizeSatelPartitions bewaart knopnamen, ook bij verborgen partitie", () => {
  const parts = sanitizeSatelPartitions([
    {
      number: 1,
      name: "Woning",
      arm_modes: [
        { mode: 2, name: "Avond", quiet_exit: true },
        { mode: "0", name: "Weg", quiet_exit: false }
      ]
    },
    {
      number: 2,
      name: "Schuur",
      visible: false,
      follow_partition: 1,
      armModes: [{ mode: 2, name: "Aanwezig", quiet_exit: true }]
    }
  ]);
  assert.equal(parts.length, 2);
  assert.deepEqual(parts[0]?.arm_modes, [
    { mode: 2, name: "Avond", quiet_exit: true },
    { mode: 0, name: "Weg", quiet_exit: false }
  ]);
  assert.equal(parts[1]?.visible, false);
  assert.equal(parts[1]?.follow_partition, 1);
  assert.deepEqual(parts[1]?.arm_modes, [
    { mode: 2, name: "Aanwezig", quiet_exit: true }
  ]);
});

test("sanitizeSatelPartitions houdt Afwezig als knoptekst", () => {
  const parts = sanitizeSatelPartitions([
    {
      number: 1,
      name: "Woning",
      arm_modes: [{ mode: 0, name: "Afwezig", quiet_exit: false }]
    }
  ]);
  assert.deepEqual(parts[0]?.arm_modes, [
    { mode: 0, name: "Afwezig", quiet_exit: false }
  ]);
});

test("preserveSatelPartitionButtons houdt knoppen als de PUT ze weglaat", () => {
  const previous = {
    satel: {
      enabled: true,
      partitions: [
        {
          number: 1,
          name: "Woning",
          arm_modes: [{ mode: 2, name: "Avond", quiet_exit: true }]
        }
      ]
    }
  } as HouseConfig;
  const incoming = {
    satel: {
      enabled: true,
      partitions: [{ number: 1, name: "Woning" }]
    }
  } as HouseConfig;
  preserveSatelPartitionButtons(incoming, previous);
  assert.deepEqual(incoming.satel?.partitions?.[0]?.arm_modes, [
    { mode: 2, name: "Avond", quiet_exit: true }
  ]);
});

test("preserveSatelPartitionButtons houdt zojuist opgeslagen knopnamen bij stale PUT", () => {
  const previous = {
    satel: {
      enabled: true,
      partitions: [
        {
          number: 1,
          name: "Woning",
          arm_modes: [{ mode: 2, name: "Avond", quiet_exit: true }]
        }
      ]
    }
  } as HouseConfig;
  const incoming = {
    satel: {
      enabled: false,
      partitions: [
        {
          number: 1,
          name: "Woning",
          arm_modes: [{ mode: 2, name: "nachtmodus", quiet_exit: true }]
        }
      ]
    }
  } as HouseConfig;
  preserveSatelPartitionButtons(incoming, previous);
  assert.equal(incoming.satel?.enabled, false);
  assert.deepEqual(incoming.satel?.partitions?.[0]?.arm_modes, [
    { mode: 2, name: "Avond", quiet_exit: true }
  ]);
});
