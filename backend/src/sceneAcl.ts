import type { AuthedRequest } from "./auth";
import { currentUser } from "./auth";
import { buildGAIndex } from "./config";
import { isStaffRole } from "./roles";
import type { HouseConfig, Scene, SceneAction, SceneMediaAction, Schedule, User } from "./types";
import { userMayUseDevice } from "./userAccess";

function gaOwners(cfg: HouseConfig, ga: string): string[] {
  const roles = buildGAIndex(cfg).get(ga as never) ?? [];
  return [...new Set(roles.map((r) => r.deviceId))];
}

export function sceneActionAllowed(
  user: User | undefined,
  role: string | undefined,
  cfg: HouseConfig,
  action: SceneAction
): boolean {
  if (isStaffRole(role) || isStaffRole(user?.role)) return true;
  const owners = gaOwners(cfg, action.ga);
  if (owners.length === 0) return false;
  return owners.some((id) => userMayUseDevice(user, role, cfg, id));
}

export function mediaActionAllowed(
  user: User | undefined,
  role: string | undefined,
  cfg: HouseConfig,
  action: SceneMediaAction
): boolean {
  if (isStaffRole(role) || isStaffRole(user?.role)) return true;
  const deviceId = "deviceId" in action ? action.deviceId : undefined;
  if (!deviceId) return false;
  return userMayUseDevice(user, role, cfg, deviceId);
}

export function scenePayloadAllowed(
  user: User | undefined,
  role: string | undefined,
  cfg: HouseConfig,
  scene: Scene
): string | null {
  if (isStaffRole(role) || isStaffRole(user?.role)) return null;
  if (scene.knx?.ga) {
    const owners = gaOwners(cfg, scene.knx.ga);
    if (owners.length === 0) return `knx ga ${scene.knx.ga} niet toegestaan`;
    if (!owners.some((id) => userMayUseDevice(user, role, cfg, id))) {
      return `knx ga ${scene.knx.ga} niet toegestaan`;
    }
  }
  for (const a of scene.actions ?? []) {
    if (!sceneActionAllowed(user, role, cfg, a)) {
      return `actie-GA ${a.ga} niet toegestaan`;
    }
  }
  for (const a of scene.mediaActions ?? []) {
    if (!mediaActionAllowed(user, role, cfg, a)) {
      return "media-device niet toegestaan";
    }
  }
  return null;
}

export function schedulePayloadAllowed(
  req: AuthedRequest,
  cfg: HouseConfig,
  schedule: Schedule
): string | null {
  const user = currentUser(req);
  const role = req.user?.role;
  if (isStaffRole(role) || isStaffRole(user?.role)) return null;

  const action = schedule.action;
  if (action.kind === "actions") {
    for (const a of action.actions) {
      if (!sceneActionAllowed(user, role, cfg, a)) {
        return `schedule GA ${a.ga} niet toegestaan`;
      }
    }
  }

  for (const c of schedule.conditions ?? []) {
    if (c.kind === "device" || c.kind === "logic") {
      if (!userMayUseDevice(user, role, cfg, c.deviceId)) {
        return `condition device ${c.deviceId} niet toegestaan`;
      }
      if (c.kind === "device") {
        for (const a of c.actions) {
          if (!sceneActionAllowed(user, role, cfg, a)) {
            return `condition GA ${a.ga} niet toegestaan`;
          }
        }
      }
    }
  }
  return null;
}
