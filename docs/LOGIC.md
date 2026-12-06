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

- `trigger` — primaire start (legacy); installer spiegelt `triggers[0]`
- `triggers` — optioneel, **óf**-lijst van starts (knx | alarm | intercom |
  media | time | astro). Runtime gebruikt `triggers` als die gezet is.
- `conditionsEnabled` — `false` = negeer voorwaarden (alleen trigger)
- `conditions` — optioneel, allemaal **én**:
  - alarm (+ Satel-`armMode` / KNX-`knxMode`)
  - `astro` met `phase` `dark`|`light` (+ optionele `offsetMin`) —
    vereist `project.location`
  - tijdvenster / KNX-status
- `steps` — geordende acties (scène, KNX-schrijf, media, wachten) met
  `delayMs`
- `description` — automatisch gegenereerd in de installer
- `cooldownSec` — default 2 s tegen herhaal-triggers

### Voorbeeld: aanwezigheidssimulatie (2 regels)

1. **Start** — `triggers`: zonsondergang **óf** alarm inschakelen;
   voorwaarden: alarm aan **én** donker; stap: scène afwezigheid.
2. **Stop** — trigger: vaste tijd; voorwaarde: alarm aan; stap: scène uit.

## Runtime

`backend/src/logicRuntime.ts` hangt aan KNX `stateChanged`, Satel/KNX-alarm
statuscache, intercom-ring (VoIP), media-commands en time/astro-timers
(dezelfde `nextFireTime` / `isAstroDark` als schedules).
