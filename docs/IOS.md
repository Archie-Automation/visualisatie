# iOS-app (Archie Home)

De **app** heet **Archie Home**. De software/server op de NUC is **Archie OS**.

Voorbereiding in de repo staat klaar. Bouwen/signeren kan **alleen op een Mac** (Xcode).

## Al vastgelegd

| Item | Waarde |
|------|--------|
| Bundle ID | `com.archieautomation.archieos` |
| Display name (homescreen / store) | Archie Home |
| Platform map | `app/ios/` |
| Permissions | camera, mic, local network, ATS voor LAN HTTP, background audio/voip/push |
| URL scheme | `archieos://` (Universal Links voor `*.archiecloud.nl/pair` → in Xcode Associated Domains) |

Iconen: `python app/tooling/make_ios_icons.py` (bron: `assets/images/app_icon.png`).

## Als de Mac binnen is (eerste keer)

1. Mac: Xcode uit App Store, inloggen met je Apple ID (Developer-lid als enrollment klaar is).
2. Clone/repo openen, in `app/`:
   ```bash
   flutter pub get
   cd ios && pod install && cd ..
   open ios/Runner.xcworkspace
   ```
3. Xcode → Runner target → **Signing & Capabilities**:
   - Team = jouw Personal Team / Developer Program
   - Bundle ID laten op `com.archieautomation.archieos`
4. Capabilities toevoegen wanneer nodig:
   - **Associated Domains**: `applinks:*.archiecloud.nl` (koppellinks)
   - **Push Notifications** (later, met Firebase/APNs)
   - **Background Modes** staan al deels in Info.plist
5. iPhone USB → vertrouwen → Developer Mode aan → Run (▶).
6. Release:
   ```bash
   flutter build ipa
   ```
   Of Archive in Xcode → Distribute → TestFlight.

## App Store Connect (na Developer-lid)

1. Nieuwe app: bundle id `com.archieautomation.archieos`, naam **Archie Home**.
2. Support URL + Privacy URL op je website (zakelijke mail op die pagina).
3. Demo in de app gebruiken voor App Review (“geen hardware nodig”).
4. Eerst TestFlight, daarna store (publiek of unlisted).

## Let op

- Zonder betaald Developer-lidmaatschap: alleen beperkt “Personal Team”-testen.
- ID Verification Rejected → wachten op Apple Support-reset; daarna Individual enrollen.
- Android `applicationId` / namespace: `com.archieautomation.archiehome` (iOS bundle: `com.archieautomation.archieos`). Nieuwe id = opnieuw installeren naast oude sideload.
