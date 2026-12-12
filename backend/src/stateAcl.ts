import { buildGAIndex, getConfig } from "./config";
import { isStaffRole } from "./roles";
import type { GAState, User } from "./types";
import { userMayUseDevice } from "./userAccess";

/** Filter bus snapshot: staff ziet alles; user alleen GAs van toegestane devices. */
export function filterStatesForUser(
  states: GAState[],
  user: User | undefined,
  role: string | undefined
): GAState[] {
  if (isStaffRole(role) || isStaffRole(user?.role) || !user?.access) {
    return states;
  }
  const cfg = getConfig();
  const index = buildGAIndex(cfg);
  const allowedGas = new Set<string>();
  for (const [ga, roles] of index) {
    if (roles.some((r) => userMayUseDevice(user, role, cfg, r.deviceId))) {
      allowedGas.add(ga);
    }
  }
  return states.filter((s) => allowedGas.has(s.ga));
}
