# Huisbrede logica (soft-automatisering)

Technische configuratie → **Logica**. Regels die systemen koppelen
(alarm, KNX-knop, intercom, media, klok/zon) met een geordende
stappenlijst en automatische Nederlandse omschrijving.

## Belangrijk

Logica draait **alleen op de NUC**. Als de server offline is, vuurt
geen enkele regel. KNX-hardware, het alarmpaneel en native media
blijven zelfstandig werken. Gebruik logica om te *verrijken*, niet om
kritieke bediening te vervangen.

## Config

`house.json` → top-level `logics[]` (los van WTW-`logics` en van
`schedules`).

Elke regel heeft:

- `trigger` — knx | alarm | intercom | media | time | astro
- `conditionsEnabled` — `false` = negeer voorwaarden (alleen trigger)
- `conditions` — optioneel, allemaal **én** (alarm+modus / tijdvenster /
  KNX-status). Alarmvoorwaarden kunnen Satel-`armMode` (0–3) en/of
  KNX-`knxMode` (`aanwezig`/`afwezig`) eisen terwijl het alarm aan staat.
- `steps` — geordende acties (scène, KNX-schrijf, media, wachten) met
  `delayMs`
- `description` — automatisch gegenereerd in de installer
- `cooldownSec` — default 2 s tegen herhaal-triggers

## Runtime

`backend/src/logicRuntime.ts` hangt aan KNX `stateChanged`, Satel/KNX-alarm
statuscache, intercom-ring (VoIP), media-commands en time/astro-timers
(dezelfde `nextFireTime` als schedules).
