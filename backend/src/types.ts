export type GA = string; // "x/y/z"

export type DeviceType =
  | "light_switch"
  | "light_dimmer"
  | "switch_actuator"
  | "rgbw_ww"
  | "shading"
  | "position_actuator"
  | "climate"
  | "media_sonos"
  | "media_bluesound"
  | "media_heos"
  | "camera"
  | "intercom"
  | "fireplace"
  | "ac"
  | "fan"
  | "universal"
  | "lutron_homeworks";

/**
 * Lutron Homeworks-load via #OUTPUT (integration ID uit Lutron integration report).
 * Telnet staat op `house.lutron`; optioneel legacy `homeworksDeviceId` voor oudere configs.
 */
export interface LutronLoadOutputBinding {
  integrationId: number;
  loadType: "dimmer" | "switch" | "shade";
  /** Fade in seconden bij set level (optioneel). */
  fadeSeconds?: number;
  /** Legacy: apart `lutron_homeworks`-apparaat als gateway. */
  homeworksDeviceId?: string;
}

export interface LightSwitchGA {
  switch?: GA;
  switch_status?: GA;
}

export interface LightDimmerGA extends LightSwitchGA {
  dim_value?: GA;
  dim_status?: GA;
}

export interface ShadingGA {
  up_down: GA;
  stop_step?: GA;
  position?: GA;
  position_status?: GA;
  slat?: GA;
  slat_status?: GA;
  /** DPT 1.x — 1 while the shade is moving; UI may blink the status icon. */
  moving?: GA;
}

/** Visual/functional variant of a shading device.
 *  - `blind`:    horizontal/vertical blinds w/ slat tilt (typical KNX jalousie)
 *  - `roller`:   roller shutter (position only, no slats)
 *  - `curtain`:  curtains/drapes (icon change only, same commands)
 *  - `jalousie`: same as `blind` but explicitly exposes a slats slider
 *                even when a dedicated slat GA isn't set (fallback 0..100).
 *  - `screen`:   zip/ritsscreen (vertical)
 *  - `sheers`:   inbetween gordijn / vitrage (horizontal like curtain)
 *  - `awning`:   markies (angled) */
export type ShadingSubtype =
  | "blind"
  | "roller"
  | "curtain"
  | "jalousie"
  | "screen"
  | "sheers"
  | "awning";

export interface ClimateGA {
  /** DPT 9.001 - gemeten temperatuur (lezen). */
  actual_temp: GA;
  /**
   * Schrijven. Absoluut: DPT 9.001 (°C).
   * Relatief (`climate.setpointControl`): verschuiving, DPT 6.010 of 9.002 (K).
   */
  setpoint: GA;
  /** Zelfde DPT als `setpoint`. Optioneel: terugmelding van de thermostaat. */
  setpoint_status?: GA;
  /** DPT 20.102 - HVAC-modus (schrijven). */
  mode?: GA;
  /** DPT 20.102 - HVAC-modus status (lezen). */
  mode_status?: GA;
  /**
   * DPT 1.100 (Heat/Cool) - schrijven: 1 = verwarmen, 0 = koelen.
   * Alleen zichtbaar als userCanSwitchMode: true.
   */
  hvac_mode?: GA;
  /** DPT 1.100 - lezen: huidige verwarm/koel-modus van het systeem. */
  hvac_mode_status?: GA;
  /** DPT 1.x - melding: ruimte vraagt actief om warmte. */
  heat_demand?: GA;
  /** DPT 1.x - melding: ruimte vraagt actief om koude. */
  cool_demand?: GA;
}

/** A single confirmation prompt that the UI shows before firing a command.
 *  Pass `true` for the default copy, or a string for a custom message. */
export type ConfirmPrompt =
  | boolean
  | string
  | {
      title?: string;
      message?: string;
      /** 4-digit PIN the user must enter before the action fires. */
      pin?: string;
    };

/** Per-device opt-in for "are you sure?" dialogs. Backend is just the
 *  config carrier — actually showing the dialog is a Flutter concern. */
export interface DeviceConfirm {
  /** Confirm before turning the device ON / running its main action
   *  (open door, start fireplace, etc.). */
  on?: ConfirmPrompt;
  /** Confirm before turning the device OFF. */
  off?: ConfirmPrompt;
  /** Per-button / per-action override (keyed by button id for universal
   *  devices, or by `"release"` / `"doorbell"` for intercom). */
  actions?: Record<string, ConfirmPrompt>;
}

export interface DeviceBase {
  id: string;
  name: string;
  favorite?: boolean;
  /** Vaste of extra systeemtegel op het startscherm. */
  systemId?: string;
  /** Gebouw voor een apparaat zonder kamer. Kamerapparaten erven de verdieping. */
  buildingId?: string;
  /** Ask the user to confirm potentially disruptive commands. */
  confirm?: DeviceConfirm;
}

export interface LightSwitchDevice extends DeviceBase {
  type: "light_switch";
  /** Standaard `knx`. Met `lutron` worden commando’s naar Lutron #OUTPUT gestuurd i.p.v. KNX. */
  control?: "knx" | "lutron";
  /** Lutron output integration ID (project → Lutron). */
  lutronIntegrationId?: number;
  /** Legacy; gebruik `lutronIntegrationId`. */
  lutronOutput?: LutronLoadOutputBinding;
  ga: LightSwitchGA;
}

/** KNX aan/uit zonder lamp-categorie (stekker, pomp, relais, …). */
export interface SwitchActuatorDevice extends DeviceBase {
  type: "switch_actuator";
  /** Icoon uit de schakelaar-set (plug, pump, valve, …). */
  icon?: string;
  ga: LightSwitchGA;
}

export interface LightDimmerDevice extends DeviceBase {
  type: "light_dimmer";
  control?: "knx" | "lutron";
  lutronIntegrationId?: number;
  lutronOutput?: LutronLoadOutputBinding;
  ga: LightDimmerGA;
}

/** KNX DPT 232.600 RGB triplet (red/green/blue 0–255). */
export interface Rgb232Triplet {
  red: number;
  green: number;
  blue: number;
}

/**
 * RGB / warmwit / koudwit driver (KNX).
 *
 * Modes:
 * - `channels`       : aparte GA per kanaal (r/g/b/w/ww/cw).
 *                      `channelScale`: `byte` = DPT 5.010 (0–255, default),
 *                      `percent` = DPT 5.001 (0–100 %).
 * - `rgb232`         : één GA, DPT 232.600 (RGB).
 * - `rgbw251`        : één GA, DPT 251.600 (RGBW, 6 bytes via writeRaw).
 * - `hsv`            : hue (DPT 5.003) + sat (DPT 5.001) + bright (DPT 5.001)
 *                      + optioneel `w`.
 * - `tunable_white`  : zie `twControl`.
 * - `composite`      : één GA, ruwe APDU (`writeRaw`), 1–14 bytes.
 *
 * `twControl` (alleen `tunable_white`):
 * - `ww_cw`        : aparte warm/koud kanalen
 * - `cct_percent`  : helderheid % + CCT % (0%=warm…100%=koud), dimmer-achtig
 * - `kelvin`       : helderheid + absolute Kelvin (DPT 9.001)
 * - `kelvin_u16`   : helderheid % + absolute Kelvin (DPT 7.600)
 */
export interface RgbwWwGA {
  /** Aan/uit (DPT 1.001, optioneel). */
  on?: GA;
  on_status?: GA;
  r?: GA;
  g?: GA;
  b?: GA;
  /** Onafhankelijk witkanaal. */
  w?: GA;
  /** Warmwit / koudwit. */
  ww?: GA;
  cw?: GA;
  composite?: GA;
  /** DPT 232.600 */
  rgb232?: GA;
  rgb232_status?: GA;
  /** DPT 251.600 */
  rgbw251?: GA;
  rgbw251_status?: GA;
  /** HSV: hue 0–360° (DPT 5.003). */
  hue?: GA;
  hue_status?: GA;
  /** HSV: saturatie 0–100 % (DPT 5.001). */
  sat?: GA;
  sat_status?: GA;
  /**
   * Helderheid. Bij `cct_percent` / `kelvin_u16` / `hsv`: DPT 5.001 %.
   * Bij `kelvin` (9.001): vaak DPT 5.010 byte.
   */
  bright?: GA;
  bright_status?: GA;
  dim_value?: GA;
  dim_status?: GA;
  /** Absolute Kelvin, DPT 9.001. */
  kelvin?: GA;
  kelvin_status?: GA;
  /** Absolute Kelvin, DPT 7.600. */
  kelvin_u16?: GA;
  kelvin_u16_status?: GA;
  /** Relatieve CCT %, DPT 5.001 (0%=warm … 100%=koud). */
  cct?: GA;
  cct_status?: GA;
}

export type RgbwWwMode =
  | "channels"
  | "composite"
  | "rgb232"
  | "rgbw251"
  | "hsv"
  | "tunable_white";

export type RgbwWwTwControl = "ww_cw" | "cct_percent" | "kelvin" | "kelvin_u16";

export interface RgbwWwConfig {
  mode: RgbwWwMode;
  /** Alleen `channels`: `byte` (5.010) of `percent` (5.001). Default `byte`. */
  channelScale?: "byte" | "percent";
  /** Alleen `tunable_white`. Ontbreekt → afleiden uit gevulde GA's. */
  twControl?: RgbwWwTwControl;
  /** Telegramlengte voor `composite` (1–14, standaard 14). */
  payloadBytes?: number;
  /** Minimale Kelvin (standaard 2200). */
  kelvinMin?: number;
  /** Maximale Kelvin (standaard 6500). */
  kelvinMax?: number;
}

export interface RgbwWwDevice extends DeviceBase {
  type: "rgbw_ww";
  /** `lutron`: Clear Connect Type X via de QSX-processor. `knx` blijft de groepadressen gebruiken. */
  control?: "knx" | "lutron";
  /** LEAP-zone op de QSX. Niet het kamernummer en niet poort 8902. */
  lutronIntegrationId?: number;
  lutronOutput?: LutronLoadOutputBinding;
  ga: RgbwWwGA;
  rgbwWw: RgbwWwConfig;
}

export interface ShadingUi {
  /** Position (0–100 %) slider; requires `ga.position`. */
  showPositionSlider?: boolean;
  /** Up / open move command. */
  showMoveUp?: boolean;
  /** Stop / step (uses `stop_step` GA). */
  showMoveStop?: boolean;
  /** Down / close move command. */
  showMoveDown?: boolean;
  /** When a position slider is shown, also show the move button row below it. */
  showMoveButtonsUnderSlider?: boolean;
  /** Lamellen / slat tilt slider. */
  showSlatSlider?: boolean;
  /** Lamellen in kleine stappen (±5 %) via `ga.slat`. */
  showSlatStepButtons?: boolean;
}

export interface ShadingDevice extends DeviceBase {
  type: "shading";
  /** Visual variant (default `"blind"`). Drives icon + whether the
   *  slat slider is rendered. */
  subtype?: ShadingSubtype;
  /** Prefer a continuous position slider over up/down/stop buttons
   *  when the driver exposes `ga.position`. Defaults to `true`. */
  slider?: boolean;
  /** Which controls appear in the customer app (installateur vinkt aan/uit). */
  shadingUi?: ShadingUi;
  control?: "knx" | "lutron";
  lutronIntegrationId?: number;
  /** Lutron output integration ID voor lamelhoek (tilt), apart van de positie. */
  lutronSlatIntegrationId?: number;
  lutronOutput?: LutronLoadOutputBinding;
  ga: ShadingGA;
}

/** Percentage-aansturing via KNX jaloezie-object (kleppen, ramen, …). */
export interface PositionActuatorDevice extends DeviceBase {
  type: "position_actuator";
  /** Prefer a continuous position slider over up/down/stop buttons
   *  when the driver exposes `ga.position`. Defaults to `true`. */
  slider?: boolean;
  /** Which controls appear in the customer app (same keys as shading). */
  shadingUi?: ShadingUi;
  /**
   * In de klant-app bij Zonwering / gordijn. Default `true`.
   * `false`: geen kamer-/systeemtegel zonwering; wel custom systeemtegel.
   */
  showInShading?: boolean;
  /**
   * Status en schuif omkeren. Standaard: 0% open, 100% dicht.
   * `true`: 0% dicht, 100% open.
   */
  invertPosition?: boolean;
  ga: ShadingGA;
}

/** Optionele capabilities-configuratie voor het klimaatapparaat. */
export interface ClimateModeVisibility {
  comfort?: boolean;
  standby?: boolean;
  economy?: boolean;
  buildingProtection?: boolean;
}

export interface ClimateConfig {
  /** Systeem kan verwarmen (standaard: true). */
  canHeat?: boolean;
  /** Systeem kan koelen (standaard: false). */
  canCool?: boolean;
  /**
   * Gebruiker mag zelf schakelen. Als false: alleen status-indicatie,
   * geen schakelknop in de app.
   */
  userCanSwitchMode?: boolean;
  /**
   * Hoe lang de omschakelknop na gebruik geblokkeerd blijft.
   * Formaat "u:mm" (bijv. "4:00"). "0:00" = geen blokkade, wel waarschuwing.
   */
  hvacSwitchLockDuration?: string;
  /** Minimum instelbare temperatuur in °C (standaard 5). */
  minTemp?: number;
  /** Maximum instelbare temperatuur in °C (standaard 35). */
  maxTemp?: number;
  /** Stapgrootte voor setpoint aanpassing (0.1, 0.5 of 1.0, standaard 0.5). */
  tempStep?: 0.1 | 0.5 | 1.0;
  /**
   * Hoe de app het setpoint schrijft. Ontbreekt = absoluut (DPT 9.001, °C).
   * - `relative_6.010`: verschuiving, 1 byte, resolutie 0,1 K (−12,8…12,7)
   * - `relative_9.002`: verschuiving, 2 byte float, temperatuurverschil in K
   */
  setpointControl?: "absolute" | "relative_6.010" | "relative_9.002";
  /** Per bedrijfsmodus aan/uit (DPT 20.102). false = niet zichtbaar in app. */
  modes?: ClimateModeVisibility;
}

export interface ClimateDevice extends DeviceBase {
  type: "climate";
  ga: ClimateGA;
  /** Optionele capabilities/weergave-instellingen. */
  climate?: ClimateConfig;
}

/* --------------------------------------------------------------------- */
/*  Media players                                                        */
/* --------------------------------------------------------------------- */

export interface SonosConfig {
  /** IP or DNS of the zone coordinator. Leave undefined + set `room` to
   *  resolve via SSDP discovery on boot (best-effort). */
  host?: string;
  /** SOAP port, default 1400. Only override for Sonos simulators. */
  port?: number;
  /** Sonos zone/room name as configured in the Sonos app. Used for
   *  discovery fallback when `host` isn't set. */
  room?: string;
  /** Spotify Connect device name for this zone, if it differs from the
   *  device `name`/`room`. Used to target playback via Spotify Connect. */
  spotifyDeviceName?: string;
}

/**
 * Inbound KNX bindings for a media player. The NUC executes these; it never
 * writes these GAs back (a wall rocker is command-only).
 */
export type MediaKnxAction =
  | "playPause"
  | "volumeDim"
  | "mute"
  | "next"
  | "previous"
  | "nextPreset"
  | "previousPreset";

export interface MediaKnxConfig {
  /** DPT 1.001 — rising 1 toggles play/pause; 0 (release) is ignored. */
  playPause?: GA[];
  /** DPT 3.007 — one GA for dim up/down; 0 = stop. */
  volumeDim?: GA[];
  /** DPT 1.001 — rising 1 toggles mute; 0 (release) is ignored. */
  mute?: GA[];
  /** DPT 1.001 — rising 1. Playlist: next/previous track. Radio favourite: next/previous station. */
  next?: GA[];
  /** DPT 1.001 — rising 1. Playlist: previous track. Radio favourite: previous station. */
  previous?: GA[];
  /** DPT 1.001 — every bit 1 plays the next Sonos favourite / BluOS preset. */
  nextPreset?: GA[];
  /** DPT 1.001 — every bit 1 plays the previous favourite / preset. */
  previousPreset?: GA[];
  /**
   * When true, volume dim scales every zone in the current group
   * (same proportional rule as the in-app group slider). Default false:
   * only this zone moves; grouped neighbours keep their levels.
   */
  volumeAffectsGroup?: boolean;
}

export interface SonosDevice extends DeviceBase {
  type: "media_sonos";
  sonos: SonosConfig;
  knx?: MediaKnxConfig;
}

export interface BluesoundConfig {
  host: string;
  /** BluOS HTTP port, default 11000. */
  port?: number;
  /** Spotify Connect device name for this player, if it differs from the
   *  device `name`. Used to target playback via Spotify Connect. */
  spotifyDeviceName?: string;
}

export interface BluesoundDevice extends DeviceBase {
  type: "media_bluesound";
  bluesound: BluesoundConfig;
  knx?: MediaKnxConfig;
}

export interface HeosConfig {
  /** IP or hostname of any HEOS speaker on the network (CLI :1255). */
  host: string;
  /** HEOS CLI port, default 1255. */
  port?: number;
  /** Player name as shown in the HEOS app; used to resolve `pid`. */
  player?: string;
}

export interface HeosDevice extends DeviceBase {
  type: "media_heos";
  heos: HeosConfig;
  knx?: MediaKnxConfig;
}

/** Transport state shared by every media player tile. */
export type MediaTransport = "playing" | "paused" | "stopped" | "buffering";

/** A playable preset (Sonos favourite or Bluesound preset slot). */
export interface MediaPreset {
  id: string;
  name: string;
  /** Optional small artwork thumbnail URL (as served by the device). */
  image?: string;
  /** Content URI — used for direct playback (more reliable than name lookup). */
  uri?: string;
}

/** Denon Quick Select or HEOS input the player can start and the logic can watch. */
export interface MediaActivity {
  /** `quick:1` … `quick:6`, or `input:inputs/tvaudio`. */
  id: string;
  name: string;
}

/** Unified snapshot of a media player, broadcast over the WS channel. */
export interface MediaState {
  deviceId: string;
  /** Brand — lets the UI pick iconography. */
  brand: "sonos" | "bluesound" | "heos";
  online: boolean;
  transport: MediaTransport;
  title?: string;
  artist?: string;
  album?: string;
  /** URL that the app can fetch directly (camera-like passthrough is
   *  unnecessary; Sonos/BluOS art URLs are served over plain HTTP). */
  albumArt?: string;
  /** Current source label, e.g. "Spotify" or "Radio Paradise". */
  source?: string;
  /** 0..100 volume. Null means "unknown" (device offline). */
  volume?: number;
  muted?: boolean;
  /** Max volume of this zone's group (coordinator + members). Only when grouped. */
  groupVolume?: number;
  /** Position/duration in seconds (best effort — not all streams report). */
  position?: number;
  duration?: number;
  /** ISO timestamp of the last successful poll. */
  lastUpdate?: string;
  /** Raw content URI of the currently playing item (for artwork fallback). */
  currentUri?: string;
  /** Cached preset list so the UI can render the picker without a
   *  follow-up request. */
  presets?: MediaPreset[];
  /** HEOS Quick Selects, or inputs when the receiver reports no Quick Selects. */
  activities?: MediaActivity[];
  /** Activity ids that are active right now. */
  activeActivityIds?: string[];
  /** Zone grouping state. Only present when actively tracked. */
  groupRole?: "coordinator" | "member" | "standalone";
  /** IDs of member zones (only set when role = coordinator). */
  groupMemberIds?: string[];
  /** ID of the coordinator zone (only set when role = member). */
  groupCoordinatorId?: string;
}

/** A normalized, directly-playable search hit. */
export interface MediaSearchResult {
  /** Stable id for the UI list (we use the playRef). */
  id: string;
  kind: "track" | "album" | "artist" | "playlist" | "radio" | "favorite";
  title: string;
  subtitle?: string;
  /** Proxied artwork URL (served via /api/media-art). */
  image?: string;
  /** Brand-specific playable reference: Sonos content URI or BluOS playURL. */
  playRef: string;
}

/** A group of results under a heading (e.g. "Favorieten", "Spotify"). */
export interface MediaSearchSection {
  title: string;
  results: MediaSearchResult[];
}

export interface CameraConfig {
  rtsp: string;
  /** Optioneel: korte naam voor go2rtc (a-z, 0-9, streepje). Leeg of alleen spaties = afgeleid van apparaat-id (niet `""` in JSON). */
  path?: string;
  aspect?: string;
  codec?: "h264" | "h265";
  republish?: boolean;
  directHls?: string;
  /** Optional lower-res RTSP for fast thumbnails; live uses `rtsp`. */
  previewRtsp?: string;
  sources?: string[];
  /** go2rtc native RTSP: append `#media=video` (skips odd audio; helps WebRTC/HLS). */
  go2rtcVideoOnly?: boolean;
  /** go2rtc native RTSP: append `#backchannel=0` for glitchy view-only NVRs. */
  go2rtcBackchannel0?: boolean;
  /** With `go2rtcFfmpeg`, transcode live to H264 with short GOP (Synology / fragile RTSP). */
  go2rtcFfmpeg?: boolean;
  /** Legacy UI flag; go2rtc uses RTSP/TCP by default (no extra fragment needed). */
  go2rtcRtspTcp?: boolean;
}

export interface CameraDevice extends DeviceBase {
  type: "camera";
  camera: CameraConfig;
}

export type IntercomKind =
  | "doorbird"
  | "twoN"
  | "sip"
  | "axis"
  | "mobotix"
  | "siedle"
  | "comelit"
  | "unifi"
  | "other";

/** Legacy: app registreerde als de intercom op een externe PBX. */
export interface IntercomSipConfig {
  webSocketUrl?: string;
  uri?: string;
  authorizationUser?: string;
  password?: string;
  displayName?: string;
}

export type IntercomReleaseMode = "knx" | "doorbird" | "http";

export type VoipEndpointType = "panel" | "phone" | "app";

export interface VoipEndpoint {
  id: string;
  name: string;
  type: VoipEndpointType;
  ext: string;
  password: string;
  /** House-user id. One SIP identity per login; never shared. */
  userId?: string;
}

export interface VoipCallGroup {
  id: string;
  name: string;
  ext: string;
  /** Indoor `voip.endpoints[].id` — tablets/telefoons in deze belgroep. */
  memberIds: string[];
  /** Afringduur in seconden (minimum 5, standaard 30). */
  timeoutSec?: number;
}

/** Eigen Asterisk-PBX op de NUC. Wachtwoorden blijven server-side. */
export interface VoipConfig {
  enabled?: boolean;
  bindIp?: string;
  /** Advertised registrar: LAN-IP or hostname of the NUC. Phones and the app register here. */
  host?: string;
  sipPort?: number;
  wsPort?: number;
  wssPort?: number;
  rtpStart?: number;
  rtpEnd?: number;
  /** AMI-secret, nooit naar clients. */
  amiSecret?: string;
  endpoints?: VoipEndpoint[];
  groups?: VoipCallGroup[];
}

export interface IntercomHttpRelease {
  method?: "GET" | "POST";
  url: string;
  headers?: Record<string, string>;
  body?: string;
  insecureTls?: boolean;
}

/** Icoon + opschrift voor een deuropener (intercom of DoorBird-relais). */
export type IntercomReleaseGlyph = "door" | "gate" | "garage";

/** Eén DoorBird-relais (`open-door.cgi?r=`). */
export interface IntercomDoorbirdRelay {
  /** Query `r` — meestal `"1"` of `"2"`. */
  id: string;
  /** Label in de app, bijv. "Voordeur" of "Garage". */
  name: string;
  glyph?: IntercomReleaseGlyph;
}

/** DoorBird LAN-API (open-door.cgi); credentials blijven op de server in house.json. */
export interface IntercomDoorbirdConfig {
  host: string;
  port?: number;
  /** HTTPS (poort 443 standaard); LAN-certificaat is zelfondertekend. */
  useTls?: boolean;
  /** Bij `useTls`: negeer TLS-certificaatfouten (aanbevolen op LAN). Standaard true. */
  insecureTls?: boolean;
  username: string;
  password: string;
  /**
   * Legacy: enkel relais-id. Gebruik `relays` voor namen/iconen.
   * Query-parameter `r` voor open-door (bijv. "1", "2"). Standaard "1".
   */
  relay?: string;
  /** Benoemde relais (1 of 2). Leeg/absent → legacy `relay` of `"1"`. */
  relays?: IntercomDoorbirdRelay[];
}

export interface IntercomConfig {
  /** Fabrikant / gesprekskanaal — geen KNX. */
  kind?: IntercomKind;
  /** RTSP-camerastream van het deurstation (`rtsp://` of `rtsps://`). */
  rtsp: string;
  path?: string;
  aspect?: string;
  codec?: "h264" | "h265";
  sources?: string[];
  doorbell?: { ga: GA };
  /** Standaard KNX als `release.ga` gezet is; expliciet voor DoorBird-only. */
  releaseMode?: IntercomReleaseMode;
  release?: {
    ga: GA;
    pulseMs?: number;
  };
  doorbird?: IntercomDoorbirdConfig;
  sip?: IntercomSipConfig;
  /**
   * SIP-account zoals ingesteld op het fysieke deurstation (2N / DoorBird / Axis).
   * Indoor tablets/telefoons krijgen een eigen account via `voip.endpoints` — niet hier.
   */
  sipExt?: string;
  sipPassword?: string;
  /** Belgroep (`voip.groups[].id`) die overgaat bij belknop 1. */
  ringGroupId?: string;
  /**
   * Extra fysieke knoppen op hetzelfde deurstation (knop 2, 3, …).
   * Elke knop belt het intern nummer van die belgroep; deuropen blijft deze intercom.
   */
  ringButtons?: IntercomRingButton[];
  /** Enkele DTMF-toets tijdens het gesprek om het slot te openen. Standaard `#`. */
  dtmfDigit?: string;
  /** Icoon en opschrift van de open-knop in de app. Standaard deur. */
  releaseGlyph?: IntercomReleaseGlyph;
  /**
   * Toon deze deurbelcamera ook op de Camera's-pagina (alleen beeld, geen microfoon).
   */
  showInCameras?: boolean;
  httpRelease?: IntercomHttpRelease;
  /**
   * Optionele passcode voor de HTTP ring-webhook (`POST /api/webhooks/ring/:id`).
   * Configureer dezelfde code in DoorBird / 2N als webhook-URL-parameter `passcode`.
   * Leeg laten = webhook accepteert elke aanroep (alleen op vertrouwd LAN).
   */
  webhookPasscode?: string;
}

/** Extra belknop op het deurstation → andere SIP-belgroep, zelfde slot/camera. */
export interface IntercomRingButton {
  ringGroupId: string;
}

export interface IntercomDevice extends DeviceBase {
  type: "intercom";
  intercom: IntercomConfig;
}

/* --------------------------------------------------------------------- */
/*  Fireplace — analog (switch + level) or discrete (pulse contacts)        */
/* --------------------------------------------------------------------- */

/** Single push-button style KNX object (DPT1 pulse). */
export interface FireplacePulseChannel {
  ga: GA;
  /** True then false after this many ms (default 250). */
  pulseMs?: number;
}

/** Level control via separate contacts (aan/uit/hoger/lager). */
export interface FireplaceDiscreteLevel {
  on?: FireplacePulseChannel;
  off?: FireplacePulseChannel;
  up?: FireplacePulseChannel;
  down?: FireplacePulseChannel;
}

/** Status feedback bits (DPT1) — optional; used with discrete pulse control. */
export interface FireplaceStatusBits {
  /** Fault / alarm. */
  error?: { ga: GA };
  /** No fuel / empty. */
  fuel?: { ga: GA };
  /** Fire active / working. */
  working?: { ga: GA };
  /** Ready for operation. */
  ready?: { ga: GA };
}

export interface FireplaceConfig {
  /**
   * `analog` = schakel + slider (percent of 0–10 V / 0–3 V weergave op de bus als DPT5).
   * `discrete` = pulscommando’s op aparte GA’s voor start/stop/omhoog/omlaag.
   * Optional `statusBits` adds Error/Fuel/Working/Ready feedback (4 extra GAs).
   * `protocol: "planika"` = alleen 1 schrijven (puls in KNX); geen onOff-GA; status via statusBits.
   * `protocol: "mertik_gv60"` = app-puls 1→0 op start/stop/omhoog/omlaag.
   * `protocol: "analog_interface"` = aan/uit-bit + analoge vlam 0–10 V / 0–3 V (bus 0–100 %).
   */
  controlMode?: "analog" | "discrete";
  protocol?: "planika" | "mertik_gv60" | "analog_interface";
  /** Ontbreekt bij Planika: geen aan/uit-GA, status komt uit `statusBits`. */
  onOff?: { ga: GA; statusGa?: GA };
  flame?: {
    ga: GA;
    statusGa?: GA;
    /** If set, the slider snaps between `1..steps` (discrete DPT5.010 bytes).
     *  If unset, the flame is modelled as a 0..100 percent (DPT5.001). */
    steps?: number;
    /** UI only: slider labels as % or estimated volts (bus value still 0..100). */
    levelDisplay?: "percent" | "volt_10" | "volt_3";
    /**
     * Percent bands per visible step (1..N). When present, the bus uses DPT5.001
     * (0–100 %): selecting step k sends `write` or midpoint of [min,max].
     * `steps` should equal `stepRanges.length` (enforced in validation).
     */
    stepRanges?: { min: number; max: number; write?: number }[];
    /**
     * DPT5.001 (0–100 %) dat na `fireplace.on` true naar `flame.ga` gaat
     * (ontstekings-/startniveau). Alleen analoge interface.
     */
    onPercent?: number;
  };
  discreteLevel?: FireplaceDiscreteLevel;
  /** Four status contact GAs (bit). Combinations: error+fuel=Refuelling, working+ready=Wait/Cooling. */
  statusBits?: FireplaceStatusBits;
  safetyLockout?: { ga: GA };
}

export interface FireplaceDevice extends DeviceBase {
  type: "fireplace";
  fireplace: FireplaceConfig;
}

/* --------------------------------------------------------------------- */
/*  Air conditioning — on/off, setpoint, mode, fan speed                 */
/* --------------------------------------------------------------------- */

export interface AcModeOption {
  label: string;
  value: number;
  icon?: string;
  /** Ventilatorstatus: inclusief ondergrens. Samen met [max]. */
  min?: number;
  /** Ventilatorstatus: inclusief bovengrens. Samen met [min]. */
  max?: number;
}

export interface AcConfig {
  onOff: { ga: GA; statusGa?: GA };
  setpoint: { ga: GA; statusGa?: GA; min?: number; max?: number; step?: 0.1 | 0.5 | 1 };
  actualTemp?: { ga: GA };
  mode?: {
    ga: GA;
    statusGa?: GA;
    options: AcModeOption[];
  };
  fanSpeed?: {
    ga: GA;
    statusGa?: GA;
    options: AcModeOption[];
  };
  /** Gebruiker mag zelf omschakelen tussen verwarmen/koelen. */
  userCanSwitchMode?: boolean;
  /** Vergrendelduur na omschakelen (`u:mm`, bijv. `0:02`). */
  hvacSwitchLockDuration?: string;
  /**
   * Per modus zichtbaar in app (sleutel = icon, bijv. `snow`, `flame`, `auto`).
   * Ontbreekt een sleutel: standaard alleen koelen/verwarmen zichtbaar.
   */
  modeVisibility?: Record<string, boolean>;
}

export interface AcDevice extends DeviceBase {
  type: "ac";
  ac: AcConfig;
}

/* --------------------------------------------------------------------- */
/*  Fan — MV-standen (zelfde 3 types als mechanische ventilatie)          */
/*  Legacy: on/off + speed + optional oscillate/direction                 */
/* --------------------------------------------------------------------- */

export type FanMvModel = "mv_1contact" | "mv_scene" | "mv_0_10v";

export interface FanConfig {
  /** Zelfde stand-modellen als WTW mechanische ventilatie. */
  model?: FanMvModel;
  mv?: WtwMvConfig;
  onOff?: { ga: GA; statusGa?: GA };
  speed?: {
    ga: GA;
    statusGa?: GA;
    /**
     * Aansturingsmodus:
     * - `steps`   : discrete standen (0..N), schrijft DPT 5.010.
     * - `byte`    : continue slider 0–255, DPT 5.010.
     * - `percent` : continue slider 0–100, DPT 5.001.
     * Standaard: `steps` als `steps` is ingesteld, anders `percent`.
     */
    speedMode?: "steps" | "byte" | "percent";
    /** Aantal discrete standen (2..10). Alleen bij `speedMode: "steps"`. */
    steps?: number;
    /** Optionele naamlabels per stand, bijv. ["Laag","Middel","Hoog"]. */
    stepLabels?: string[];
  };
  oscillate?: { ga: GA; statusGa?: GA };
  direction?: { ga: GA; statusGa?: GA };
}

export interface FanDevice extends DeviceBase {
  type: "fan";
  fan: FanConfig;
}

/* --------------------------------------------------------------------- */
/*  Universal — customer-configurable multi-button panel                 */
/* --------------------------------------------------------------------- */

/** A single telegram that a universal-button writes. */
export type UniversalRole =
  | "bit"
  | "byte"
  | "percent"
  | "temperature"
  | "raw_int"
  | "scene";

export interface UniversalAction {
  ga: GA;
  role: UniversalRole;
  /** Numeric for byte/percent/temperature, boolean for bit. */
  value: number | boolean;
}

export interface UniversalButton {
  id: string;
  label: string;
  icon?: string;
  /** Main tap action. */
  action: UniversalAction;
  /** Optional second tap action — useful for toggles where tapping
   *  again should send a different value. If set, tapping toggles
   *  between `action` and `actionOff` based on `statusGa`. */
  actionOff?: UniversalAction;
  /** Optional long-press telegram on the same GA/DPT as `action`. */
  actionLong?: UniversalAction;
  /**
   * When true, long press stores the short-press KNX scene (DPT 18 bit7).
   * Mutually exclusive with `actionLong`. Default off — long press is optional.
   */
  sceneStoreOnLong?: boolean;
  /** Hold duration before long press fires (ms). Default 500. */
  longPressMs?: number;
  /** If set, the UI reads this GA to decide whether the button is "on". */
  statusGa?: GA;
  /** The value in `statusGa` that means "on". Defaults to `true`/1. */
  statusOnValue?: number | boolean;
  /** Visual emphasis. */
  style?: "primary" | "neutral" | "brass" | "danger";
  /**
   * Optional per-button confirmation prompt.
   * - `true`                → default "Weet je zeker?" dialog.
   * - `{ pin: "1234" }`    → 4-digit PIN entry.
   * - `{ message: "..." }` → custom text.
   */
  confirm?: ConfirmPrompt;
  /** Confirmation for long press. Independent from `confirm`. */
  confirmLong?: ConfirmPrompt;
}

/** Optional analog stand for a terrace heater. Bus value stays DPT5 0–100 %. */
export interface HeaterLevelConfig {
  /** volt_0_10: 0 % = 0 V. volt_1_10: 10 % = 1 V, 100 % = 10 V. */
  scale: "volt_0_10" | "volt_1_10";
  ga: GA;
  /** Written to `ga` after the on-bit, same role as fireplace `onPercent`. */
  onPercent?: number;
  steps?: number;
  stepRanges?: { min: number; max: number; write?: number; label?: string }[];
}

export interface UniversalConfig {
  columns?: number; // default 2
  /** Icon name shown in the group chip and tile header (e.g. "bolt", "home"). */
  icon?: string;
  buttons: UniversalButton[];
  /** Terrace heater: optional 0–10 V / 1–10 V stand buttons. Absent = off. */
  level?: HeaterLevelConfig;
}

export interface UniversalDevice extends DeviceBase {
  type: "universal";
  universal: UniversalConfig;
}

/* --------------------------------------------------------------------- */
/*  WTW — Warmte-Terugwin / HRV ventilatie                               */
/* --------------------------------------------------------------------- */

/** KNX data point types supported by the WTW device for buttons and status. */
export type WtwDpt =
  // ── 1-bit ───────────────────────────────────────────────────────────────
  | "1.001"   // boolean: aan/uit, actief/inactief
  | "1.002"   // boolean: true/false
  | "1.008"   // up/down
  | "1.009"   // open/close
  | "1.011"   // active/inactive
  // ── 1-byte signed ───────────────────────────────────────────────────────
  | "6.001"   // DPT6.001 signed byte −128..127
  // ── 1-byte unsigned ─────────────────────────────────────────────────────
  | "5.001"   // percentage 0–100 %
  | "5.010"   // unsigned byte 0–255 (stand, teller)
  // ── 2-byte unsigned ─────────────────────────────────────────────────────
  | "7.001"   // unsigned int 0–65535 (dagenteller e.d.)
  // ── 2-byte signed ───────────────────────────────────────────────────────
  | "8.001"   // signed 2-byte (flow rate e.d.)
  // ── 2-byte float ────────────────────────────────────────────────────────
  | "9.001"   // temperatuur (°C)
  | "9.002"   // temperatuurverschil (K)
  | "9.004"   // verlichtingssterkte (lux)
  | "9.005"   // windsnelheid (m/s)
  | "9.006"   // luchtdruk (Pa)
  | "9.007"   // relatieve vochtigheid (%RH)
  | "9.008"   // luchtkwaliteit / CO₂ (ppm)
  | "9.009"   // volumestroom (m³/h)
  | "9.020"   // spanning (mV)
  | "9.021"   // stroom (mA)
  // ── 4-byte unsigned ─────────────────────────────────────────────────────
  | "12.001"  // unsigned 32-bit (0–4 294 967 295)
  // ── 4-byte signed ───────────────────────────────────────────────────────
  | "13.001"  // signed 32-bit
  // ── 4-byte float ────────────────────────────────────────────────────────
  | "14.019"  // elektrisch vermogen (W)
  | "14.068"  // windsnelheid (m/s) IEEE754
  // ── Speciaal ────────────────────────────────────────────────────────────
  | "hex";    // Allen voor status: waarde als hex-string weergeven

/** Welk WTW-model; bepaalt welke GAs en functies de installer toont. */
export type WtwModel =
  | "zehnder_comfoConnect"
  | "duco_connectivity_board"
  | "mv_1contact"
  | "mv_scene"
  | "mv_0_10v"
  | "modbus_universal";

export type WtwZehnderStandId =
  | "away"
  | "stand1"
  | "stand2"
  | "stand3"
  | "auto"
  | "boost";

export type WtwZehnderLogicStandId = Exclude<WtwZehnderStandId, "auto">;

export type WtwZehnderLogicAfter =
  | "previous"
  | "auto"
  | "stand1"
  | "stand2"
  | "stand3"
  | "away";

export type WtwLogicJoin = "or" | "and";

export interface WtwLogicClause {
  ga: string;
  value?: string | number;
  equals?: boolean;
  minutes?: number;
}

/**
 * Temperatuurstijging-trigger: als een KNX-temperatuur (DPT 9.001)
 * met minstens `deltaDeg` °C stijgt binnen `windowSec` seconden → trigger.
 * Gebruik: temperatuursensor op een waterleiding (douche, CV-retour, …).
 */
export interface WtwTempRiseTrigger {
  ga: string;
  /** Minimale stijging in °C om te triggeren. */
  deltaDeg: number;
  /** Tijdvenster in seconden waarbinnen de stijging moet plaatsvinden. */
  windowSec: number;
}

/**
 * Wanneer status-GA = waarde voor N min → stand.
 * Meerdere statussen: whenJoin en/of. Einde: duur, of tot untilWhen (en/of).
 * Daarna: vorige stand (incl. Auto) of een gekozen stand.
 *
 * `triggerMode`:
 *  - `"status"` (default): wanneer GA = waarde (bestaand gedrag).
 *  - `"tempRise"`: wanneer temperatuur met x °C stijgt binnen y seconden.
 */
export interface WtwZehnderLogic {
  id: string;
  enabled?: boolean;
  label?: string;
  /** `"status"` (default) of `"tempRise"`. */
  triggerMode?: "status" | "tempRise";
  /** Temperatuurstijging-trigger. Alleen gebruikt als triggerMode = tempRise. */
  tempRise?: WtwTempRiseTrigger;
  triggerGa?: string;
  /** Vergelijkingswaarde (DPT van het groepsadres). Oud: triggerEquals. */
  triggerValue?: string | number;
  /** @deprecated gebruik triggerValue; true = 1, false = 0. */
  triggerEquals?: boolean;
  /** 0 = meteen bij status. */
  triggerMinutes?: number;
  /** Tweede wanneer-voorwaarde (legacy; gebruik `when`). */
  orGa?: string;
  orValue?: string | number;
  orEquals?: boolean;
  orMinutes?: number;
  /** Wanneer-statussen. Leeg = triggerGa (+ orGa). */
  when?: WtwLogicClause[];
  whenJoin?: WtwLogicJoin;
  standId: WtwZehnderLogicStandId;
  end?: "duration" | "untilStatus";
  /** Duur van de stand als end = duration. */
  minutes: number;
  untilGa?: string;
  untilValue?: string | number;
  /** @deprecated gebruik untilValue. */
  untilEquals?: boolean;
  untilMinutes?: number;
  untilWhen?: WtwLogicClause[];
  untilJoin?: WtwLogicJoin;
  /** Default previous. */
  after?: WtwZehnderLogicAfter;
}

/**
 * Zehnder ComfoConnect KNX: elke stand is 1-bit schrijven (waarde 1) met
 * een eigen status-bit. Auto is aan/uit; handmatige standen (1–3, afwezig,
 * boost) schrijven altijd eerst Auto uit. Boost vanuit Auto: na afloop
 * Auto weer aan. Boost-tijd: set-GA schrijven, status-set-GA lezen
 * (DPT 7.001, app in minuten, bus in seconden). Aftellen in de app.
 */
export interface WtwZehnderComfoConnect {
  awayGa?: string;
  awayStatusGa?: string;
  stand1Ga?: string;
  stand1StatusGa?: string;
  stand2Ga?: string;
  stand2StatusGa?: string;
  stand3Ga?: string;
  stand3StatusGa?: string;
  autoGa?: string;
  autoStatusGa?: string;
  boostGa?: string;
  boostStatusGa?: string;
  /** Ingestelde boostduur schrijven, DPT 7.001, seconden. */
  boostTimeGa?: string;
  /** Teruglezing van de ingestelde boostduur, DPT 7.001, seconden. */
  boostTimeStatusGa?: string;
  /** Standaard boostduur in minuten. */
  minutes?: number;
  faultGa?: string;
  filterGa?: string;
  filterDaysGa?: string;
  logics?: WtwZehnderLogic[];
}

/* ---------- Duco stand-byte mapping ---------------------------------- */

export type DucoStandId = "auto" | "away" | "stand1" | "stand2" | "stand3";

export type DucoLogicStandId = Exclude<DucoStandId, "auto">;

export type DucoLogicAfter =
  | "previous"
  | "auto"
  | "stand1"
  | "stand2"
  | "stand3"
  | "away";

/** Duco logic: identical structure to Zehnder but without boost. */
export interface WtwDucoLogic {
  id: string;
  enabled?: boolean;
  label?: string;
  triggerMode?: "status" | "tempRise";
  tempRise?: WtwTempRiseTrigger;
  triggerGa?: string;
  triggerValue?: string | number;
  triggerEquals?: boolean;
  triggerMinutes?: number;
  orGa?: string;
  orValue?: string | number;
  orEquals?: boolean;
  orMinutes?: number;
  when?: WtwLogicClause[];
  whenJoin?: WtwLogicJoin;
  standId: DucoLogicStandId;
  end?: "duration" | "untilStatus";
  minutes: number;
  untilGa?: string;
  untilValue?: string | number;
  untilEquals?: boolean;
  untilMinutes?: number;
  untilWhen?: WtwLogicClause[];
  untilJoin?: WtwLogicJoin;
  after?: DucoLogicAfter;
}

/**
 * Duco Connectivity Board (Modbus TCP via KNX).
 * Eén command-GA (byte 0-255) en één status-GA (byte).
 * Stand-mapping: 0=auto, 7=afwezig, 8=stand1, 9=stand2, 10=stand3.
 */
export interface WtwDucoConnectivityBoard {
  commandGa?: string;
  statusGa?: string;
  faultGa?: string;
  filterGa?: string;
  filterDaysGa?: string;
  logics?: WtwDucoLogic[];
}

/* ---------- MV (mechanische ventilatie) ------------------------------- */

/** Gebruikersdefineerde stand voor 0–10V MV. */
export interface MvStand {
  id: string;
  label: string;
  /** Percentage (0-100). Wordt als byte (0-255) op de bus geschreven. */
  percent: number;
}

/**
 * MV logic: identiek aan Duco-logica maar standId is een vrije string
 * ("low"/"high" voor 1-contact, "low"/"mid"/"high" voor scene,
 * of een stand-id uit de stands-array voor 0–10V).
 */
export interface WtwMvLogic {
  id: string;
  enabled?: boolean;
  label?: string;
  triggerMode?: "status" | "tempRise";
  tempRise?: WtwTempRiseTrigger;
  triggerGa?: string;
  triggerValue?: string | number;
  triggerEquals?: boolean;
  triggerMinutes?: number;
  orGa?: string;
  orValue?: string | number;
  orEquals?: boolean;
  orMinutes?: number;
  when?: WtwLogicClause[];
  whenJoin?: WtwLogicJoin;
  /** Stand-id: "low"/"high"/"mid" of custom id uit stands[]. */
  standId: string;
  end?: "duration" | "untilStatus";
  minutes: number;
  untilGa?: string;
  untilValue?: string | number;
  untilEquals?: boolean;
  untilMinutes?: number;
  untilWhen?: WtwLogicClause[];
  untilJoin?: WtwLogicJoin;
  /** "previous" of een stand-id. */
  after?: string;
}

/**
 * Mechanische Ventilatie (MV). Drie varianten:
 * - mv_1contact: 1 bit aan/uit (hoog/laag)
 * - mv_scene: KNX scene-adres met 3 scene-nummers (laag/midden/hoog)
 * - mv_0_10v: byte (0-255) met instelbare standen
 */
export interface WtwMvConfig {
  /* 1-contact */
  switchGa?: string;
  switchStatusGa?: string;
  /* scene */
  sceneGa?: string;
  sceneLow?: number;
  sceneMid?: number;
  sceneHigh?: number;
  /* 0-10v */
  commandGa?: string;
  statusGa?: string;
  stands?: MvStand[];
  logics?: WtwMvLogic[];
}

/* ---------- Modbus Universal ----------------------------------------- */

export type ModbusDpt = "bit" | "byte" | "uint16" | "temperature";

/** Één instelbare stand voor de universele Modbus-variant. */
export interface WtwModbusStand {
  id: string;
  label: string;
  /** Waarde die naar commandGa geschreven wordt (0/1 voor bit, 0-255 voor byte). */
  value: number;
  /** Optioneel: eigen GA voor deze stand (override van gedeelde commandGa). */
  ga?: string;
  /** Optioneel: eigen DPT voor deze stand (override van gedeelde commandDpt). */
  dpt?: ModbusDpt;
}

/**
 * Diagnose-/statusregel: storing, filter, foutcode, etc.
 * Elk item is een leesbaar GA met een DPT-keuze.
 */
export interface WtwModbusDiag {
  id: string;
  label: string;
  ga?: string;
  dpt?: ModbusDpt;
  /** Optioneel: GA om te schrijven (bijv. filter-reset bit). */
  resetGa?: string;
  resetDpt?: ModbusDpt;
  resetValue?: number | boolean;
}

export interface WtwModbusConfig {
  commandGa?: string;
  commandDpt?: ModbusDpt;
  statusGa?: string;
  statusDpt?: ModbusDpt;
  stands?: WtwModbusStand[];
  diagnostics?: WtwModbusDiag[];
  logics?: WtwMvLogic[];
}

export interface WtwConfig {
  model?: WtwModel;
  zehnder?: WtwZehnderComfoConnect;
  duco?: WtwDucoConnectivityBoard;
  mv?: WtwMvConfig;
  modbus?: WtwModbusConfig;
}

export interface WtwDevice extends DeviceBase {
  type: "wtw";
  wtw: WtwConfig;
}

/* --------------------------------------------------------------------- */
/*  Meldingen — KNX alarm/notification monitor                           */
/* --------------------------------------------------------------------- */

/** Urgency level of a single alert item. */
export type MeldingUrgency =
  | "urgent"           // Storing / kritiek — rood
  | "belangrijk"       // Waarschuwing — oranje
  | "minder_belangrijk"; // Informatie — goud/geel

export interface MeldingItem {
  id: string;
  /**
   * `waarde` toont de live buswaarde (temperatuur, CO₂, …).
   * Ontbreekt of `melding`: alarmregel.
   */
  kind?: "melding" | "waarde";
  /** Door de installateur opgegeven onderwerp, bijv. "Filter vuil". */
  label: string;
  /** KNX groepsadres (leesadres). */
  ga: string;
  /** DPT bepaalt de weergave en actief-detectie. */
  dpt: WtwDpt;
  urgency: MeldingUrgency;
  /**
   * Welke waarde betekent "melding actief"?
   * Default: 1 / true voor 1-bit DPTs, elke waarde ≠ 0 voor de rest.
   */
  activeValue?: number | boolean;
  /**
   * Vergelijking t.o.v. [activeValue] (niet 1-bit).
   * Default `"eq"`. `gt`/`lt`/`gte`/`lte` = hoger/lager dan.
   */
  activeCompare?: "eq" | "gt" | "lt" | "gte" | "lte";
  /** Optioneel icoon uit de icon-library. */
  icon?: string;
  /** Optioneel: custom tekst als de melding actief is. */
  activeLabel?: string;
  /** Optioneel: custom tekst als de melding inactief is. */
  inactiveLabel?: string;
  /**
   * Notificatie naar de apps zodra de melding actief wordt.
   * Weglaten: aan bij urgent, uit bij de rest.
   */
  notify?: boolean;
  /**
   * Reset vanuit de app.
   * `same_ga`: schrijf 0 op [ga]. `reset_ga`: schrijf 1 op [resetGa].
   * Ontbreekt = geen resetknop. Zet in ETS cyclisch zenden op [ga],
   * anders blijft de storing na reset weg zolang de oorzaak bestaat.
   */
  resetMode?: "same_ga" | "reset_ga";
  /** Eigen groepsadres voor reset (alleen bij `resetMode: "reset_ga"`). */
  resetGa?: string;
}

export interface MeldingConfig {
  items: MeldingItem[];
}

export interface MeldingDevice extends DeviceBase {
  type: "melding";
  melding: MeldingConfig;
}

/* --------------------------------------------------------------------- */
/*  Lutron Homeworks — telnet integratie + knop → KNX mappings            */
/* --------------------------------------------------------------------- */

export interface LutronTelnetConfig {
  /** Wanneer true en `host` gezet: backend maakt telnet-verbinding + monitoring. */
  enabled?: boolean;
  /** Hostname of IP van de processor (of `bridgeHost` als fallback). */
  host?: string;
  /** Standaard 23. */
  port?: number;
  /** Leeg = geen login-prompt handling. */
  username?: string;
  /** Alleen server-side in house.json; wordt uit config voor clients gestript. */
  password?: string;
  /**
   * Commando’s direct na login (zonder \\r\\n in JSON).
   * Standaard: `["#MONITORING,3,1"]` (button monitoring aan).
   */
  postLoginCommands?: string[];
}

/** Eén KNX-schrijfactie vanuit een Lutron-mapping. */
export interface LutronKnxBinding {
  ga: GA;
  /** Busrol; kiest de DPT (zie `ROLE_DPT`). */
  role: string;
  value: number | boolean | number[] | Rgb232Triplet;
  /**
   * `value` = één telegram met `value`.
   * `toggle` = wissel tussen `value` en `valueOff` op basis van de laatste status.
   * `pulse` = `value`, daarna de tegenwaarde.
   * `hold` = indrukken start (dimmen of zonwering), loslaten stuurt stop.
   * Weglaten + `pulseMs` op een bit = puls (oude koppelingen).
   */
  send?: "value" | "toggle" | "pulse" | "hold";
  /**
   * Alleen bij zonwering vasthouden (`role: "up_down"`).
   * Loslaten schrijft stop/stap (DPT 1.007) naar dit adres.
   */
  stopGa?: GA;
  /** Alleen bij `send: "toggle"`. */
  valueOff?: number | boolean;
  /** Status voor toggle. Weglaten = `ga`. */
  statusGa?: GA;
  /** Alleen bij puls: duur ms tot de tegenwaarde. */
  pulseMs?: number;
  /** Alleen bij `function` dim_1 / dim_2: 4-bit dimadres (DPT 3.007). `ga` is dan schakelen. */
  dimGa?: GA;
}

/**
 * KNX-tastfunctie op één Lutron-knop. Weglaten = `moment`: één actie, één telegram.
 * - `dim_1`: kort schakelen (op status), lang dimmen met wisselende richting.
 * - `dim_2`: kort aan of uit, lang dimmen in één richting (`knx.value` true = aan/helderder).
 * - `shade_1`: lang op/neer met wisselende richting, kort stop/lamel.
 * - `shade_2`: lang op of neer (`knx.value` true = neer), kort stop/lamel.
 * Bij dimmen is `knx.ga` schakelen en `knx.dimGa` dimmen; bij zonwering `knx.ga`
 * op/neer en `knx.stopGa` stop/lamel.
 */
export type LutronButtonFunction = "moment" | "dim_1" | "dim_2" | "shade_1" | "shade_2";

/** Lutron `~DEVICE,integration,component,action` → KNX. */
export interface LutronButtonToKnxMapping {
  id: string;
  label: string;
  integrationId: number;
  componentNumber: number;
  /** Bijv. 3 = press, 4 = release. Weglaten = elke actie op dit component. Alleen bij `moment`. */
  actionNumber?: number;
  function?: LutronButtonFunction;
  knx: LutronKnxBinding;
}

/**
 * Certificaat van een gekoppelde HomeWorks QSX / RadioRA 3 (LEAP, poort 8081).
 * `privateKey` blijft op de server; de app krijgt alleen `paired`.
 */
export interface LutronLeapConfig {
  paired?: boolean;
  certificate?: string;
  privateKey?: string;
  rootCertificate?: string;
}

/** Centrale Lutron Homeworks-koppeling (technische configuratie, zoals `knx`). */
export interface HouseLutronConfig {
  /** Legacy: gebruikt als `telnet.host` ontbreekt. */
  bridgeHost?: string;
  telnet?: LutronTelnetConfig;
  /** HomeWorks QSX: LEAP na eenmalig koppelen. Vervangt telnet op poort 23/8902. */
  leap?: LutronLeapConfig;
  /** Keypad `~DEVICE` → KNX (optioneel). */
  buttonToKnx?: LutronButtonToKnxMapping[];
}

export interface LutronHomeworksConfig {
  /** Legacy: gebruikt als `telnet.host` ontbreekt. */
  bridgeHost?: string;
  zoneAddress?: string;
  telnet?: LutronTelnetConfig;
  buttonToKnx?: LutronButtonToKnxMapping[];
}

export interface LutronHomeworksDevice extends DeviceBase {
  type: "lutron_homeworks";
  lutronHomeworks: LutronHomeworksConfig;
}

export type Device =
  | LightSwitchDevice
  | LightDimmerDevice
  | SwitchActuatorDevice
  | RgbwWwDevice
  | ShadingDevice
  | PositionActuatorDevice
  | ClimateDevice
  | SonosDevice
  | BluesoundDevice
  | HeosDevice
  | CameraDevice
  | IntercomDevice
  | FireplaceDevice
  | AcDevice
  | FanDevice
  | UniversalDevice
  | WtwDevice
  | MeldingDevice
  | LutronHomeworksDevice;

/* --------------------------------------------------------------------- */
/*  Scenes                                                               */
/* --------------------------------------------------------------------- */

/** One KNX write that happens when a scene is triggered. */
export interface SceneAction {
  ga: GA;
  /** Role drives DPT selection (see `ROLE_DPT` + scene role mapping). */
  role:
    | "switch"
    | "dim_value"
    | "setpoint"
    | "position"
    | "scene_number"
    | "bit"
    | "byte"
    | "percent"
    | "temperature"
    /** Raw octets on one GA (`KnxBus.writeRaw`). */
    | "raw_bytes"
    /** DPT 232.600 — `value` is `[r,g,b]` or `Rgb232Triplet`. */
    | "rgb232"
    /** DPT1 puls (aan → wacht → uit), o.a. discrete haard-contacten. */
    | "pulse";
  value: number | boolean | number[] | Rgb232Triplet;
  /** Optioneel voor `role: "pulse"` (default 250 ms). */
  pulseMs?: number;
  /** Optional delay before this specific action fires (ms). Useful to
   *  stagger telegrams so the gateway isn't hammered. */
  delayMs?: number;
}

/** Media player command stored on a scene (Sonos / Bluesound). */
export type SceneMediaAction =
  | {
      deviceId: string;
      kind: "transport";
      action: "play" | "pause" | "stop" | "next" | "previous";
      delayMs?: number;
    }
  | {
      deviceId: string;
      kind: "volume";
      value: number;
      delayMs?: number;
    }
  | {
      deviceId: string;
      kind: "mute";
      muted: boolean;
      delayMs?: number;
    }
  | {
      deviceId: string;
      kind: "preset";
      presetId: string;
      /** Display label only — not sent to the player. */
      presetName?: string;
      uri?: string;
      delayMs?: number;
    };

export interface Scene {
  id: string;
  name: string;
  icon?: string;
  /** Optional accent colour, used purely for UI rendering. Hex string,
   *  e.g. "#B08A4E". */
  color?: string;
  /** Oud enkelvoudig gebouw. Zelfde als buildingIds met één id. */
  buildingId?: string;
  /** Gebouwen waar de scene zichtbaar is. Meerdere = in elk daarvan. */
  buildingIds?: string[];
  actions: SceneAction[];
  /** Optional Sonos/Bluesound commands executed after/between KNX actions. */
  mediaActions?: SceneMediaAction[];
  /** KNX hardware scene (DPT 18.001) bound to a wall button. */
  knx?: {
    ga: GA;
    number: number;
    /** Individual address of the switch that last recalled this slot. */
    src?: string;
    switchName?: string;
    buttonName?: string;
  };
  /** Device ids learned as members of this KNX scene. */
  members?: string[];
}

export interface Room {
  id: string;
  name: string;
  icon?: string;
  cover?: string;
  devices: Device[];
  /** Per-room scenes (rendered as a strip at the top of the room). */
  scenes?: Scene[];
}

export interface Building {
  id: string;
  name: string;
  order?: number;
  icon?: string;
}

export interface Floor {
  id: string;
  name: string;
  order?: number;
  icon?: string;
  /** Verdieping hoort bij dit gebouw. Weglaten = het eerste gebouw. */
  buildingId?: string;
  rooms: Room[];
}

export interface GatewayConfig {
  host: string;
  port?: number;
  mode?: "tunneling" | "routing";
}

export type KnxAlarmSensorKind =
  | "magneetcontact"
  | "pir_beweging"
  | "trilcontact"
  | "glasbreuk"
  | "rookmelder"
  | "watermelder"
  | "gasmelder"
  | "paniekknop"
  | "sabotage";

export type KnxAlarmSensor = {
  id: string;
  name: string;
  ga: GA;
  /** Deur, beweging, rook, water, … Alleen voor de weergave. */
  kind?: KnxAlarmSensorKind;
  /** Meenemen als het alarm op aanwezig staat. */
  aanwezig?: boolean;
  /** Meenemen als het alarm op afwezig staat. */
  afwezig?: boolean;
  /** Openen start de inlooptijd in plaats van meteen de sirene. */
  inloop?: boolean;
  /**
   * "1" = NO, normaal open: alarm als de ingang aan gaat.
   * "0" = NC, normaal gesloten: alarm als de ingang uit gaat.
   * Standaard NO.
   */
  alarmOn?: "0" | "1";
};

export type UserRole = "installer" | "superuser" | "user" | "admin";

export interface User {
  id: string;
  username: string;
  displayName?: string;
  /**
   * `admin` is a legacy alias for `installer`.
   * installer — technical house/KNX config + everything else
   * superuser — customer app + user management, no technical config
   * user — only floors/rooms/functions released by staff
   */
  role: UserRole;
  passwordHash: string;
  /** Alarmcode voor het KNX-alarm. Nooit naar de app sturen. */
  alarmPinHash?: string;
  /** Alleen in het installateurscherm: er staat al een alarmcode. */
  alarmPinSet?: boolean;
  /** If false, login is rejected. Super user uses this to block the installer. */
  enabled?: boolean;
  /** Indoor SIP-toestel voor deze login (voip.endpoints id). Uniek: elk account hoogstens één toestel. */
  sipEndpointId?: string;
  /**
   * ISO timestamp until which this login's tablet should not play the
   * doorbell. Null/omit = sound on. A far-future date = until they unmute.
   */
  doorbellMutedUntil?: string;
  access?: {
    floors?: "*" | string[];
    rooms?: "*" | string[];
    /** House-wide systems (`verlichting`, `klimaat`, …). `*` or omit = all. */
    functions?: "*" | string[];
    /** Per-room function slugs. `*` = whole room. Overrides `functions` for that room. */
    roomFunctions?: Record<string, "*" | string[]>;
    /** Device ids the user may see. `*` or omit = all that pass floor/room/function. */
    devices?: "*" | string[];
    /** Home-dashboard scene ids. `*` or omit = all house scenes. */
    scenes?: "*" | string[];
    canRelease?: "*" | string[];
    talkIntercoms?: "*" | string[];
    /** If false, the user can run scenes but cannot create/edit/delete them.
     *  Defaults to `true`. Installer and superuser always can. */
    editScenes?: boolean;
  };
}

export type EnergyPointDpt =
  | "float2"
  | "float4"
  | "int16"
  | "uint16"
  | "int32"
  | "uint32"
  | "percent";

/** One KNX value. `scale` is applied after DPT decode. Omit = ×1. */
export interface EnergyKnxPoint {
  ga: GA;
  dpt: EnergyPointDpt;
  scale?: number;
}

/** EnergyZero import/export/gas tariff. Export is never copied from import. */
export interface EnergyPriceConfig {
  enabled?: boolean;
  /** EUR/kWh added to the EnergyZero price, before VAT. */
  importSurchargeEurPerKwh?: number;
  /** When true, (market + surcharge) is multiplied by 1.21. */
  importVat?: boolean;
  /**
   * fixed = a feed-in fee. market = EnergyZero plus the export surcharge.
   * Absent = no export tariff. Never copied from the import tariff.
   */
  exportMode?: "fixed" | "market";
  exportFixedEurPerKwh?: number;
  exportSurchargeEurPerKwh?: number;
  exportVat?: boolean;
  gasSurchargeEurPerM3?: number;
  gasVat?: boolean;
}

/**
 * House-level KNX energy source. Not a room device.
 * Power signs: grid > 0 import, battery > 0 discharging.
 */
export interface HouseEnergyConfig {
  enabled?: boolean;
  prices?: EnergyPriceConfig;
  knx?: {
    gridPowerW?: EnergyKnxPoint;
    solarPowerW?: EnergyKnxPoint;
    batteryPowerW?: EnergyKnxPoint;
    batterySoc?: EnergyKnxPoint;
    importEnergyKwh?: EnergyKnxPoint;
    exportEnergyKwh?: EnergyKnxPoint;
    solarEnergyKwh?: EnergyKnxPoint;
    gasM3?: EnergyKnxPoint;
  };
}

export interface HouseConfig {
  /**
   * Interne migratieversie (`houseMigrate.ts`). Ontbreekt = 0; bij load/save
   * naar actuele versie gebracht. Geen semver / app-release.
   */
  houseFormatVersion?: number;
  project: {
    id: string;
    name: string;
    timezone?: string;
    location?: { lat: number; lon: number };
  };
  /**
   * KNX-integratie. Stel `enabled: false` in om de KNX-bus volledig uit te
   * schakelen; de app start dan zonder verbindingspogingen.
   * Het hele blok mag ontbreken (zelfde effect als `enabled: false`).
   */
  knx?: {
    enabled?: boolean;
    gateway: GatewayConfig;
    physicalAddress?: string;
    /**
     * Huis-brede GAs (screensaver / klok). Niet aan een device gekoppeld.
     * Tablet mag buitentemp alleen tonen als outdoorTemperatureGa gezet is.
     */
    outdoorTemperatureGa?: string;
    /**
     * DPT 10.001 — optioneel. Indien gezet stuurt de NUC elke minuut de
     * serverklok (project-tijdzone) naar deze GA. Leeg = niet sturen.
     */
    timeGa?: string;
    /**
     * DPT 11.001 — optioneel. Indien gezet stuurt de NUC de serverdatum
     * (bij start en bij dagwissel) naar deze GA. Leeg = niet sturen.
     */
    dateGa?: string;
  };
  /** Lutron Homeworks telnet + optionele knop→KNX mappings. */
  lutron?: HouseLutronConfig;
  /** KNX-energiemeter / omvormer / accu. Live snapshot via WebSocket. */
  energy?: HouseEnergyConfig;
  /** Extra dashboard-tegels onder Systemen (naam + icoon). */
  houseSystems?: Array<{
    id: string;
    name: string;
    icon?: string;
    /** Extra devices on this tile (any type, including room-bound universal). */
    deviceIds?: string[];
    /** Alleen deze tegel op dit gebouw. Weglaten = volgen waar de apparaten staan. */
    buildingId?: string;
    /** KNX-deur: bevestigen bij alarm. Weglaten = naamheuristiek. */
    confirmWhenArmed?: boolean;
  }>;
  /** Bijgebouwen. Leeg of één stuk = geen gebouwkiezer in de app. */
  buildings?: Building[];
  floors: Floor[];
  /**
   * KNX / Lutron devices that are NOT placed in a specific room.
   * They appear in the Systemen dashboard chips and can be added to favourites,
   * but are never shown in the room navigator.
   */
  devices?: Device[];
  /** Surveillance cameras (not tied to a room). */
  cameras?: CameraDevice[];
  /** Deurbel / intercom (not tied to a room). */
  intercoms?: IntercomDevice[];
  /** Eigen SIP-PBX (Asterisk): toestellen + oproepgroepen. */
  voip?: VoipConfig;
  users?: User[];
  /** Global (house-wide) scenes — rendered on the dashboard. */
  scenes?: Scene[];
  /** Time / astro schedules — run by the backend scheduler. */
  schedules?: Schedule[];
  /**
   * House-wide soft automation (best-effort on the NUC).
   * Distinct from WTW device `logics` and from time `schedules`.
   */
  logics?: LogicRule[];
  /** Installer-defined custom logs of arbitrary group addresses (graphs). */
  logs?: LogDef[];
  /** Satel alarm integration configuration. */
  satel?: {
    enabled?: boolean;
    partitions?: Array<{
      number: number;
      name: string;
      /** Bedienpaneel-knoppen (Satel mode 0–3). */
      arm_modes?: Array<{
        mode: number;
        name: string;
        /** App: geen uitloop-piep (paneel-uitlooptijd blijft). */
        quiet_exit?: boolean;
      }>;
      /** Leeg/ontbreekt = alle gebouwen. Anders alleen deze ids. */
      building_ids?: string[];
      /** false = niet als eigen pagina; schakelt mee met follow_partition. */
      visible?: boolean;
      /** Zichtbare hoofdpartitie (1–32) waar deze verborgen partitie aan hangt. */
      follow_partition?: number;
    }>;
  };
  /**
   * Alarm op KNX-sensoren, naast Satel.
   * Nieuwe codes staan op de gebruiker (`alarmPinHash`).
   * `pinHash` is een oude huiscode en blijft geldig tot de installateur hem wist.
   */
  knxAlarm?: {
    enabled?: boolean;
    pinHash?: string;
    /** Alleen naar de app. Niet opslaan. */
    pinSet?: boolean;
    exitSeconds?: number;
    entrySeconds?: number;
    sirenGa?: GA;
    sensors?: KnxAlarmSensor[];
  };
  /**
   * Automatische software-updates. `true` (standaard) = update-banners en
   * APK-installatie worden aangeboden. `false` = updates onderdrukt.
   */
  autoUpdate?: boolean;
  /**
   * Updatekanaal. Ontbreekt of `stable` = alleen branch `main`.
   * `beta` = branch `beta` (server + tablet-APK). Nieuwe installatie blijft `stable`.
   */
  updateChannel?: "stable" | "beta";
  /**
   * Inlezen van KNX-scenes vanaf een muurknop (twee-pass contrast + store).
   * `addresses` = scene-GAs die de KNX-programmeur heeft aangemaakt (installer).
   */
  knxSceneLearn?: {
    enabled?: boolean;
    addresses?: Array<
      | {
          ga: GA;
          name?: string;
          roomId?: string;
          /** Positie van de schakelaar in de ruimte. */
          switchName?: string;
          /** Knop op die schakelaar die de scene aanroept. */
          buttonName?: string;
          /** Individueel adres van de schakelaar (bijv. 1.1.15). */
          physicalAddress?: string;
        }
      | GA
    >;
  };
  /** Wandtablet idle timeout + screensaver (Android client). */
  displayPanel?: {
    enabled?: boolean;
    idleHomeMinutes?: number;
    /** 0 = screensaver uit. */
    screensaverMinutes?: number;
    panelRoomId?: string;
    panelRoomName?: string;
    suppressScreensaverWhenMusicPlaying?: boolean;
    useOutdoorTemperature?: boolean;
    temperatureGa?: string;
    temperatureRoomId?: string;
    temperatureRoomName?: string;
  };
}

/* --------------------------------------------------------------------- */
/*  Logging — server-side time-series of group-address values            */
/* --------------------------------------------------------------------- */

export interface LogEntry {
  /** Group address to record. */
  ga: GA;
  /** Display name for this series in the graph legend. */
  label: string;
  /** Optional unit shown on the axis/legend (e.g. "°C", "%", "W"). */
  unit?: string;
}

export interface LogDef {
  id: string;
  name: string;
  entries: LogEntry[];
  /** When true, regular users see this graph under Systemen → Grafieken. */
  visibleToUsers?: boolean;
}

/* --------------------------------------------------------------------- */
/*  Schedules — time or astro triggers that run scenes / device lists    */
/* --------------------------------------------------------------------- */

/** Days-of-week bitmask using ISO weekday ordering.
 *  Index 0 = Monday … 6 = Sunday. */
export type WeekdayMask = [
  boolean, boolean, boolean, boolean, boolean, boolean, boolean
];

/** A guard that prevents a trigger from firing outside the given window.
 *  Can be a fixed "HH:MM" clock time, or another astro anchor (with its
 *  own offset) so users can say "at sunset, but not before sunrise+60m". */
export type ScheduleGuard =
  | { kind: "time"; time: string } // HH:MM, 24h local
  | {
      kind: "astro";
      event: "sunrise" | "sunset";
      offsetMin?: number; // signed minutes; default 0
    };

export type ScheduleTrigger =
  | {
      kind: "time";
      /** "HH:MM" in the project's local time zone. */
      time: string;
      days: WeekdayMask;
    }
  | {
      kind: "astro";
      event: "sunrise" | "sunset";
      /** Signed minutes relative to the solar event (negative = before). */
      offsetMin?: number;
      days: WeekdayMask;
      /** Optional lower bound – never fire earlier than this. */
      notBefore?: ScheduleGuard;
      /** Optional upper bound – never fire later than this. */
      notAfter?: ScheduleGuard;
    };

export type ScheduleSceneStep = {
  sceneId: string;
  /** Wait before this scene runs (ms). Independent of per-device scene delays. */
  delayMs?: number;
};

export type ScheduleAction =
  | {
      kind: "scene";
      /** First scene (always set for backward compatibility). */
      sceneId: string;
      /** Optional sequence. When present, this is the source of truth. */
      steps?: ScheduleSceneStep[];
    }
  | { kind: "actions"; actions: SceneAction[] };

/** Must match bus status at fire time (AND). Empty/absent = always run. */
export type ScheduleCondition =
  | {
      kind: "device";
      deviceId: string;
      /** Expected write-shaped actions; evaluator reads the matching status GA. */
      actions: SceneAction[];
    }
  | {
      kind: "logic";
      deviceId: string;
      buttonId: string;
      equals: boolean;
    };

export interface Schedule {
  id: string;
  name: string;
  /** If false the entry is kept but the scheduler skips it. */
  enabled: boolean;
  trigger: ScheduleTrigger;
  action: ScheduleAction;
  /**
   * End of the active window (time or sunrise/sunset). Window start = today's
   * trigger. Required for catch-up when enabling mid-window (e.g. sunset→23:30).
   */
  activeUntil?: ScheduleGuard;
  /**
   * When enabled flips false→true, fire once if now is inside
   * [today's trigger, activeUntil). Ignored without `activeUntil`.
   */
  catchUpOnEnable?: boolean;
  /** All must match current device/logic status or the fire is skipped. */
  conditions?: ScheduleCondition[];
  /** Populated by the scheduler after every fire; purely informational. */
  lastRun?: string; // ISO timestamp
}

/* --------------------------------------------------------------------- */
/*  House logics (soft IFTTT — NUC only)                                 */
/* --------------------------------------------------------------------- */

/** Satel/KNX alarm phase for logic triggers & conditions. */
export type LogicAlarmState =
  | "armed"
  | "disarmed"
  | "alarm"
  /** Uitlooptijd na inschakelen. */
  | "exit"
  /** Inlooptijd na openen (entry delay). */
  | "entry";

export type LogicTrigger =
  | {
      kind: "knx";
      ga: GA;
      /** Match this value (bit/number). Omit = any change. */
      value?: boolean | number | string;
      /** Default rising / to-value. */
      edge?: "to" | "change";
    }
  | {
      kind: "alarm";
      source?: "satel" | "knxAlarm" | "any";
      /** Satel partition number; omit = any / whole house. */
      partition?: number;
      state: LogicAlarmState;
    }
  | {
      kind: "intercom";
      event: "ring";
      intercomId?: string;
    }
  | {
      kind: "media";
      deviceId?: string;
      action: "play" | "pause" | "stop" | "next" | "previous" | "mute" | "volume" | "preset";
    }
  | {
      /** HEOS/Denon activity became active (app, remote, or TV). */
      kind: "heos";
      deviceId: string;
      activity: string;
    }
  | {
      kind: "time";
      time: string;
      days: WeekdayMask;
    }
  | {
      kind: "astro";
      event: "sunrise" | "sunset";
      offsetMin?: number;
      days: WeekdayMask;
    };

export type LogicCondition =
  | {
      kind: "alarm";
      source?: "satel" | "knxAlarm" | "any";
      partition?: number;
      state: LogicAlarmState;
      /**
       * Satel arm mode 0–3 while armed (Aanwezig/Nacht/Afwezig, …).
       * Ignored when state is not `armed`.
       */
      armMode?: number;
      /** KNX-alarm mode while armed. */
      knxMode?: "aanwezig" | "afwezig";
    }
  | {
      kind: "timeWindow";
      /** "HH:MM" inclusive start in project TZ. */
      from: string;
      /** "HH:MM" exclusive end; may wrap past midnight. */
      to: string;
    }
  | {
      kind: "knxStatus";
      ga: GA;
      equals: boolean | number | string;
    }
  | {
      /**
       * Solar day/night. `dark` = after sunset (+offset) until sunrise (+offset).
       * Requires `project.location`. Fail-closed without it.
       */
      kind: "astro";
      phase: "dark" | "light";
      /** Minutes added to sunset/sunrise boundary (neg = earlier). */
      offsetMin?: number;
    };

export type LogicMediaStep = {
  kind: "media";
  deviceId: string;
  delayMs?: number;
} & (
  | { mediaKind: "transport"; action: "play" | "pause" | "stop" | "next" | "previous" }
  | { mediaKind: "volume"; value: number }
  | { mediaKind: "mute"; muted: boolean }
  | { mediaKind: "preset"; presetId: string; presetName?: string; uri?: string }
  | { mediaKind: "ungroup" }
);

export type LogicStep =
  | { kind: "scene"; sceneId: string; delayMs?: number }
  | ({ kind: "knx" } & SceneAction)
  | {
      kind: "device";
      deviceId: string;
      /** Zelfde KNX-acties als een scene-regel voor dit apparaat. */
      actions: SceneAction[];
      delayMs?: number;
    }
  | LogicMediaStep
  | { kind: "wait"; delayMs: number }
  | {
      kind: "schedule";
      scheduleId: string;
      /** true = aanzetten, false = uitzetten. */
      enabled: boolean;
      delayMs?: number;
    };

export interface LogicRule {
  id: string;
  enabled: boolean;
  label?: string;
  /** Auto-generated Dutch summary; rebuilt in the installer editor. */
  description: string;
  /**
   * Primary / legacy single trigger. Runtime also honors `triggers` (OR).
   * Installer keeps this equal to `triggers[0]` when `triggers` is set.
   */
  trigger: LogicTrigger;
  /**
   * Optional OR-list of start events. Any matching trigger may fire the rule
   * (still subject to conditions + cooldown). When omitted, only `trigger`.
   */
  triggers?: LogicTrigger[];
  /**
   * When false, `conditions` are ignored (rule fires on trigger alone).
   * Omit/true = evaluate conditions (empty list = always ok).
   */
  conditionsEnabled?: boolean;
  conditions?: LogicCondition[];
  steps: LogicStep[];
  /** Skip re-fire within this window (default 2). */
  cooldownSec?: number;
  /**
   * When false, the first alarm status and the first KNX value after a
   * server start do not fire this rule. Omitted or true keeps that start fire.
   */
  runOnRestart?: boolean;
}

export interface GAState {
  ga: GA;
  value: number | boolean | string | Rgb232Triplet;
  ts: number;
  dpt?: string;
}
