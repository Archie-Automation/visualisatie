# Huisbrede logica (soft-automatisering)

**Instellingen → Automatisering → Geavanceerd** (installer), of
Technische configuratie → **Logica**. Regels die systemen koppelen
(alarm, KNX-knop, intercom, media, klok/zon) met een geordende
stappenlijst en automatische Nederlandse omschrijving.

Eenvoudige tijdschema’s blijven onder Automatisering zonder Geavanceerd.
Catch-up / actief venster zit in de tijdschema-editor achter
**Geavanceerd**.

## Belangrijk

Logica draait **alleen op de NUC**. Als de server offline is, vuurt
geen enkele regel. KNX-hardware, het alarmpaneel en native media
blijven zelfstandig werken. Gebruik logica om te *verrijken*, niet om
kritieke bediening te vervangen.

## Config

`house.json` → top-level `logics[]` (los van WTW-`logics` en van
`schedules`).

Bij elke load/save draait `houseMigrate.ts`: zet o.a. `conditionsEnabled`
expliciet, dwing `enabled` op schedule-stappen af, en **herbouwt**
`description` vanuit de huidige generator — zodat oude UI-tekst in JSON
geen ghost-bugs meer geeft. `houseFormatVersion` telt structurele
migraties.

Elke regel heeft:

- `trigger` — primaire start (legacy); installer spiegelt `triggers[0]`
- `triggers` — optioneel, **óf**-lijst van starts (knx | alarm | intercom |
  media | time | astro). Runtime gebruikt `triggers` als die gezet is.
- `conditionsEnabled` — `false` = negeer voorwaarden (alleen trigger)
- `conditions` — optioneel, allemaal **én**:
  - alarm met `state`: `armed` | `exit` (uitloop) | `entry` (inloop) |
    `disarmed` | `alarm` (+ optioneel Satel-`armMode` / KNX-`knxMode`)
  - `astro` met `phase` `dark`|`light` (+ optionele `offsetMin`) —
    vereist `project.location`
  - tijdvenster / KNX-status
- `steps` — geordende acties (scène, apparaat, KNX-schrijf, media, wachten) met
  `delayMs`. Een apparaatstap (`kind: "device"`) zet één KNX-apparaat op een
  stand, bijvoorbeeld één lamp op een dimwaarde. De installer bewaart de
  bijbehorende groepsadres-acties in `actions`.
- `description` — automatisch gegenereerd in de installer
- `cooldownSec` — default 2 s tegen herhaal-triggers
- `runOnRestart` — `false` = de eerste alarmstatus en de eerste KNX-stand
  na een serverstart of update starten deze regel niet. Ontbreekt of
  `true` = dat startvuur blijft, zoals voorheen. Latere echte wijzigingen
  starten de regel altijd.

### Voorbeeld: aanwezigheidssimulatie via tijdschema

1. **Tijdschema** “Afwezigheid aan”: trigger zonsondergang, actie = scène,
   `catchUpOnEnable` + `activeUntil` (bijv. 23:30). Standaard **uit**.
2. **Tijdschema** “Afwezigheid uit”: trigger 23:30, actie = uit-scène.
   Standaard **uit**.
3. **Logica** “alarm gaat aan” → stap `schedule` aanzetten (catch-up
   start de scène meteen als je al in het venster zit).
4. **Logica** “alarm gaat uit” → stap `schedule` uitzetten (aparte regel;
   jij kiest wanneer het schema weer uit mag).

## Runtime

`backend/src/logicRuntime.ts` hangt aan KNX `stateChanged`, Satel/KNX-alarm
statuscache, intercom-ring (VoIP), media-commands en time/astro-timers
(dezelfde `nextFireTime` / `isAstroDark` als schedules).
Na een herstart lijkt de eerste Satel-poll en de KNX-leesronde op een
trigger. Per regel bepaalt het vinkje **Activeren bij herstart van de
server** of dat startvuur mag.
