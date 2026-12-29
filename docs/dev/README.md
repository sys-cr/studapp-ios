# Entwickler-Handbuch – iOS-App

**Deutsch** · [English](#english)

Nativer iOS-Client für die Lernplattform Stud.IP. Swift 5.9, pure SwiftUI,
Module über den Swift Package Manager. Dieses Handbuch beschreibt Produktmodell,
lokales Setup, Architektur, Tests und Projekt-Konventionen. Die App heißt
Stud.App.

- Architektur im Detail: [`Architektur.md`](Architektur.md)
- Bauen und Starten: [`../install/README.md`](../install/README.md)
- Beitragen: [`../../CONTRIBUTING.md`](../../CONTRIBUTING.md)

---

## Produktmodell

- Die App ist kostenlos und quelloffen (GPL-3.0-or-later mit Zusatzbedingungen
  nach Abschnitt 7 in `SUPPLEMENTAL-TERMS.txt` und der zusätzlichen Erlaubnis
  für den Store-Vertrieb in `LICENSE.STORE-EXCEPTION.md`). Die
  Zusatzbedingungen verlangen, dass die rechtlichen Hinweise die Nennung des
  Autors und den Lizenzhinweis behalten; Ort und Gestaltung sind frei. Die
  App zeigt die Hinweise unter Einstellungen → Über, Werte zentral in
  `App/Config/ProjectAttribution.swift`.
- Es gibt keinen zentralen Server: Die App spricht nur mit der Stud.IP-Instanz
  der Hochschule (JSON:API, **OAuth 2.0 Authorization Code + PKCE, S256**),
  optional mit OpenMensa. Nutzungsstatistik sendet sie nicht.
- Alles Standortspezifische – OAuth2-Client, Branding, Links, verfügbare
  Funktionen – liefert das Stud.IP-Plugin **`app-connect`** über seine
  Discovery-Route ohne Anmeldung `GET /jsonapi.php/v1/app-connect/discovery`.
- Nutzdaten bleiben lokal in Core Data; Tokens liegen ausschließlich in der
  Keychain.
- Die Hintergrundaktualisierung nutzt `BGTaskScheduler`; neue Inhalte werden
  über lokale Mitteilungen gemeldet. Push über `app-connect` und ein Relay ist
  eine spätere Erweiterung.

## Voraussetzungen

- macOS mit **Xcode 26 oder neuer** (geprüft mit Xcode 27). Der Code baut im
  Sprachmodus Swift 5. Die App läuft ab iOS 17.
- Ein Simulator ab iOS 17; für die Snapshot-Tests einer mit iOS 27.2 oder einer
  neueren 27er-Version, denn nur dafür gelten die Referenzbilder.
- **Git LFS** für die Referenzbilder der Snapshot-Tests.
- **SwiftLint** und **SwiftFormat** für `scripts/check.sh`, in den Versionen
  aus `.github/workflows/ci.yml`. Zum Bauen der App sind sie nicht nötig.

## Einmaliges Setup

```bash
git clone https://github.com/sys-cr/studapp-ios.git
cd studapp-ios
git lfs install && git lfs pull  # Referenzbilder der Snapshot-Tests
open Stud.App.xcodeproj           # oder: xed .
```

Die SPM-Pakete unter `Packages/` löst Xcode automatisch auf. Gebaut und
gestartet wird in Xcode mit dem Schema `StudApp-Dev` (Debug) oder `StudApp`.

### Signierung: eigenes Entwicklerteam

Das Projekt enthält kein Team. Der Simulator braucht keins. Für ein echtes
Gerät oder einen App-Store-Build trägt jede Entwicklerin und jeder Entwickler
die eigene Team-ID in `Config/Signing.local.xcconfig` ein:

```
DEVELOPMENT_TEAM = ABCDE12345
```

Git ignoriert diese Datei; `Config/Signing.xcconfig` bindet sie ein und gibt das
Team an die App und beide Extensions weiter. Wer das Team stattdessen in Xcode
unter *Signing & Capabilities* wählt, ändert die Projektdatei und darf diese
Änderung nicht committen.

Bundle-ID und App Group gehören zur veröffentlichten App. Ein eigenes Team kann
sie nicht verwenden und setzt deshalb in derselben Datei eigene Werte:

```
DEVELOPMENT_TEAM = ABCDE12345
STUDAPP_BUNDLE_ID = org.example.studapp
STUDAPP_APP_GROUP = group.org.example.studapp
```

App, Widgets, File Provider und deren Entitlements übernehmen die Werte. Das
Team braucht die Capabilities App Groups, Keychain Sharing und App Attest. Der
Simulator braucht nichts davon.

Hochschulen, die den App-Nachweis von `app-connect` verlangen, lehnen selbst
signierte Builds ab: Der Nachweis gilt nur für die App aus dem App Store. Zum
Entwickeln dient eine eigene Testinstanz ohne diese Pflicht.

Kennungen: App `de.studapp.ios2`, Widgets `de.studapp.ios2.widgets`, File
Provider `de.studapp.ios2.fileprovider`, App Group `group.de.studapp2.open`,
URL-Schema `de.studapp2.open`, OAuth2-Redirect-URI
`de.studapp2.open:/oauth2/callback`.

### Lokales Stud.IP

Zum Entwickeln eignet sich jede eigene Stud.IP-Testinstanz ab 6.0. Mit
installiertem `app-connect` (ab 1.3.1 mit Forum) verbindet sich die App über deren Discovery. Ohne
Plugin wird auf der Instanz als `root` ein öffentlicher OAuth2-Client angelegt
(ohne Secret, PKCE S256,
Redirect-URI `de.studapp2.open:/oauth2/callback`, Scope `api`). Server und
Client-ID kommen aus den Umgebungsvariablen `STUDIP_BASE_URL_DEV` und
`OAUTH2_CLIENT_ID_DEV` des Schemes, mit dem die App gestartet wird. Das geteilte
Scheme `StudApp-Dev` setzt Beispielwerte für eine lokale Instanz
(`http://localhost:8062`); eigene Werte gehören in eine nicht geteilte Kopie. Ohne beide Werte gibt es keinen lokalen
Standort (nur DEBUG-Builds, siehe `App/Config/DevServerConfig.swift`).

Unverschlüsseltes `http` ist nur für `localhost` und `127.0.0.1` zulässig,
also im Simulator. Für Tests auf einem echten iPhone braucht die Testinstanz
eine `https`-Adresse.

---

## Architektur und Module

Drei SPM-Pakete plus App-Target:

| Modul | Verantwortung | Plattform |
|---|---|---|
| **App-Target** (`de.studapp.ios2`) | App-Einstieg, Tab-Navigation, `App/Features/*` (Login, Courses, Files, Announcements, Schedule, Events, Messages, Blubber, Forum, Courseware, Home, Profile, Settings), Composition Root | iOS |
| **Extensions** | Widgets (`Extensions/Widgets`), File Provider (`Extensions/FileProvider`) | iOS |
| **StudIpUI** | Design-Tokens, Theme, Barrierearm-Modus, alle `StudApp*`-Komponenten, Leer-/Fehler-/Lade-Zustände | iOS; importiert nur `StudIpCore` |
| **StudIpCore** | Domain-Entitäten, JSON:API-Client und Decoder, Org-Verzeichnis, Feature-Flags, Rollenauflösung, Repository-Protokolle, plattformneutrale Sync-Logik, Telemetrie-Ereignisse | plattformneutral (baut auch unter Linux) |
| **StudIpPlatform** | Auth (AppAuth + Keychain), Persistenz (Core Data), Hintergrund-Sync und lokale Mitteilungen, File-Provider-Unterstützung, Spotlight, OpenMensa, Telemetrie-Client | iOS; implementiert die Protokolle aus `StudIpCore` |

Jedes Paket trägt ein eigenes `README.md` mit derselben Abgrenzung in Kurzform.

Schichtung (zyklenfrei):

```
App / Feature  →  UI  →  Domain (Core)  →  Data  →  Infrastructure
```

Modulregeln:

- Feature-Code importiert nie anderen Feature-Code.
- `StudIpUI` importiert nur `StudIpCore` – keine Auth- oder Persistenzdetails.
- `StudIpCore` kennt keine Persistenzdetails; Core Data liegt in
  `StudIpPlatform`.

Ausführlich, mit externen Systemen und Datenfluss:
[`Architektur.md`](Architektur.md).

---

## JSON:API-Client und Sync

- Der JSON:API-Client ist ein `actor` und wird über `async/await` genutzt.
  Header: `Accept: application/vnd.api+json`.
- **Delta-Sync** über `filter[updated_since]=<ISO8601>` ab dem letzten
  erfolgreichen Sync. Lehnt ein Server den Filter ab, merkt sich die App das je
  Standort und Ressource (`SyncCapabilityStore`) und lädt vollständig.
- Mindestens einmal täglich werden Ankündigungen, Termine und Nachrichten
  vollständig geladen; nur wenn alle Teile gelingen, werden serverseitig
  gelöschte Einträge auch lokal entfernt.
- Fehlt einem Standort eine Ressource, wird die zugehörige Oberfläche
  ausgeblendet statt zu scheitern.
- Fehlermodell: ein `JsonApiError`; Wiederholung und Backoff liegen in der
  Sync-Schicht.

## Nutzungsstatistik

Der Matomo-Client (`MatomoClient`, `MatomoEvent`) ist mit `MatomoMockClient`
verdrahtet, der Ereignisse nur lokal hält und nichts sendet. Die Einwilligung in
den Einstellungen ist fest ausgeblendet (`SettingsView.showsUsageStatistics`).
Ein Matomo-Ziel in der Discovery eines Standorts liest die App nicht aus.

---

## Tests

| Befehl | Inhalt |
|---|---|
| `./scripts/check.sh` | alle Prüfungen auf einmal |
| `./scripts/check.sh --guards` | nur die strukturellen Wächter (Sekunden) |
| `./scripts/check.sh --tests` | nur die Tests |
| `swift test` im Ordner eines Pakets | Tests dieses SPM-Pakets |
| ⌘U in Xcode, Schema `StudApp-Dev` | App-Tests, Testplan `UnitAndSnapshot` |
| `swiftlint`, `swiftformat --lint .` | Stil (nur prüfend), dieselbe Schwelle wie CI |

Testpläne in `TestPlans/`: `UnitAndSnapshot` und `AccessibilityAudit`.
Referenzbilder der Snapshot-Tests liegen in Git LFS (`git lfs pull`).

`scripts/check.sh` ist das Gate für jede Änderung: Lint, alle Pakettests mit Abdeckung, der Simulator-Testplan,
strukturelle Wächter (Toolchain-Pins, WebView-Navigation, personenbezogene
Daten mit `privacy: .public` im Log, fehlende Texte in den Katalogen, mit
Selbsttest), die Pakettests
von StudIpPlatform und StudIpUI im Simulator (`swift test` unter macOS
kompiliert jeden `#if os(iOS)`-Test weg).

- **Property-Tests** (`PropertyTesting.swift`: Seed-Generator, feste Seeds,
  keine Abhängigkeit) decken den HTML-Sanitizer (Fixpunkt, Browser-Orakel,
  Laufzeitbudget), Link- und Bildregeln, den iCalendar-Export, die
  Stundenplan-Projektion, das Blubber-Paging bei gleichen Zeitstempeln,
  Delta-Stempel und Dateinamen ab.
- **Abdeckung:** `scripts/coverage.sh` meldet die Zeilenabdeckung je Paket
  (`swift test --enable-code-coverage` + `llvm-cov`, `xccov` für den
  Simulatorlauf); der Prüflauf scheitert, wenn ein Wert unter
  `scripts/coverage-minimum.txt` fällt.

## Continuous Integration

`.github/workflows/ci.yml` läuft bei Pull Requests und Pushes auf `main` und
`release/**`: SPDX-Prüfung (jede `.swift`-Datei trägt
`SPDX-License-Identifier: GPL-3.0-or-later`, jeder SPDX-Kopf verweist auf
`SUPPLEMENTAL-TERMS.txt`), DCO-Prüfung (jeder Commit mit
Sign-off), Lint mit den strukturellen Wächtern, Linux-Tests von `StudIpCore`
sowie unter macOS `./scripts/check.sh --tests`, der Release-Build und der
DocC-Build. Barrierefreiheits-Audit und iPad-Tests laufen in einem eigenen Job.

---

## Konventionen

- Schlanke Views, Logik in View-Models und Services; strikte Modulgrenzen.
- Keine fest eingebauten Texte – alle Strings liegen in `Localizable.xcstrings`
  (Deutsch und Englisch).
- Jede Quelldatei beginnt mit SPDX-Kennung, Copyright-Zeile und direkt danach
  `Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt`
  (geprüft von `scripts/check.sh` und CI).
- Keine Geheimnisse im Git – Tokens liegen in der Keychain; eigene Werte für
  eine Testinstanz stehen in einer nicht geteilten Kopie des Schemes.
- Kommentare beschreiben den aktuellen Code, auf Englisch, ohne Planungsbezüge.
- Barrierefreiheit (WCAG 2.2 AA) und TLS (1.3 bevorzugt, mindestens 1.2) sind
  Pflicht.

## Barrierefreiheit (WCAG 2.2 AA)

Jeder Screen unterstützt VoiceOver, Dynamic Type, reduzierte Bewegung,
reduzierte Transparenz und erhöhten Kontrast; Status wird nie nur über Farbe
vermittelt. SwiftUI-Previews decken die Pflichtzustände ab (leer, lädt,
geladen, Fehler, dunkel, große Schrift, reduzierte Bewegung).

## Sicherheit und Datenschutz (kurz)

- OAuth 2.0 als öffentlicher Client mit PKCE – kein Client-Secret im Binary.
- Nur HTTPS (TLS 1.3 bevorzugt, mindestens 1.2); keine personenbezogenen Daten
  in Logs oder URLs.
- Über Berechtigungen entscheidet der Server – die Oberfläche blendet nur aus.
- Keine externen Tracker oder Werbe-SDKs.

Sicherheitslücken melden: [`../../SECURITY.md`](../../SECURITY.md).

## English

Native iOS client for the Stud.IP learning platform. Swift 5.9, pure SwiftUI,
Swift Package Manager modules. This guide covers the product model, local
setup, architecture, tests and project conventions. The app is called
Stud.App.

- Architecture in detail: [`Architektur.md`](Architektur.md)
- Build and run: [`../install/README.md#english`](../install/README.md#english)
- Contributing: [`../../CONTRIBUTING.md`](../../CONTRIBUTING.md)

---

### Product model

- The app is free and open source (GPL-3.0-or-later with additional terms
  under section 7 in `SUPPLEMENTAL-TERMS.txt` and the additional permission
  for store distribution in `LICENSE.STORE-EXCEPTION.md`). The additional
  terms require the legal notices to keep the author attribution and the
  license notice; place and design are free. The app shows the notices in
  Settings → About, values held in one place in
  `App/Config/ProjectAttribution.swift`.
- There is no central server: the app talks only to the Stud.IP instance of the
  user's university (JSON:API, **OAuth 2.0 Authorization Code + PKCE, S256**),
  optionally to OpenMensa. It sends no usage statistics.
- Everything site-specific – OAuth2 client, branding, links, available features
  – comes from the Stud.IP plugin **`app-connect`** via its unauthenticated
  Discovery route `GET /jsonapi.php/v1/app-connect/discovery`.
- User data stays local in Core Data; tokens live exclusively in the Keychain.
- Background refresh uses `BGTaskScheduler`; new content is announced with
  local notifications. Remote push via `app-connect` and a relay is a later
  extension.

### Prerequisites

- macOS with **Xcode 26 or later** (tested with Xcode 27). The code builds in
  Swift 5 language mode. The app runs on iOS 17 and later.
- A simulator with iOS 17 or later; for the snapshot tests one with iOS 27.2 or
  a later 27 release, the only ones the reference images fit.
- **Git LFS** for the reference images of the snapshot tests.
- **SwiftLint** and **SwiftFormat** for `scripts/check.sh`, in the versions
  named in `.github/workflows/ci.yml`. Building the app does not need them.

### One-time setup

```bash
git clone https://github.com/sys-cr/studapp-ios.git
cd studapp-ios
git lfs install && git lfs pull  # reference images of the snapshot tests
open Stud.App.xcodeproj           # or: xed .
```

The SPM packages under `Packages/` are resolved automatically by Xcode. Build
and run from Xcode with the scheme `StudApp-Dev` (Debug) or `StudApp`.

#### Signing: your own development team

The project ships without a team, and the simulator needs none. For a device
or an App Store build, every developer puts their own team ID into
`Config/Signing.local.xcconfig`:

```
DEVELOPMENT_TEAM = ABCDE12345
```

Git ignores that file; `Config/Signing.xcconfig` includes it and hands the team
to the app and both extensions. Choosing the team in Xcode under *Signing &
Capabilities* instead changes the project file; do not commit that change.

Bundle ID and app group belong to the published app. Another team cannot use
them and sets its own values in the same file:

```
DEVELOPMENT_TEAM = ABCDE12345
STUDAPP_BUNDLE_ID = org.example.studapp
STUDAPP_APP_GROUP = group.org.example.studapp
```

The app, the widgets, the File Provider and their entitlements take the values
over. The team needs the capabilities App Groups, Keychain Sharing and App
Attest. The simulator needs none of this.

Universities that require the app check of `app-connect` refuse builds you sign
yourself: the check accepts only the app from the App Store. Use a test
instance of your own without that requirement for development.

Bundle identifiers: app `de.studapp.ios2`, widgets
`de.studapp.ios2.widgets`, File Provider `de.studapp.ios2.fileprovider`, app
group `group.de.studapp2.open`, URL scheme `de.studapp2.open`, OAuth2 redirect
URI `de.studapp2.open:/oauth2/callback`.

#### Local Stud.IP

Any Stud.IP test instance of your own (6.0 or later) works for development.
With `app-connect` installed (forum from 1.3.1 on) the app connects through its discovery. Without
the plugin, register a public OAuth2 client on the instance as `root` (no
secret, PKCE S256, redirect URI
`de.studapp2.open:/oauth2/callback`, scope `api`). Server and client ID come
from the environment variables `STUDIP_BASE_URL_DEV` and `OAUTH2_CLIENT_ID_DEV`
of the scheme the app is started with. The shared scheme `StudApp-Dev` sets
example values for a local instance (`http://localhost:8062`); put your own
values into an unshared copy. Without both values there is no local site (DEBUG builds only, see
`App/Config/DevServerConfig.swift`).

Plain `http` is accepted only for `localhost` and `127.0.0.1`, i.e. in the
simulator. Tests on a physical iPhone need an `https` address for the test
instance.

---

### Architecture and modules

Three SPM packages plus the app target:

| Module | Responsibility | Platform |
|---|---|---|
| **App target** (`de.studapp.ios2`) | App entry, tab navigation, `App/Features/*` (Login, Courses, Files, Announcements, Schedule, Events, Messages, Blubber, Home, Profile, Settings), composition root | iOS |
| **Extensions** | Widgets (`Extensions/Widgets`), File Provider (`Extensions/FileProvider`) | iOS |
| **StudIpUI** | Design tokens, theme, accessibility mode, all `StudApp*` components, empty/error/loading states | iOS; imports only `StudIpCore` |
| **StudIpCore** | Domain entities, JSON:API client and decoder, org directory, feature flags, role resolution, repository protocols, platform-neutral sync logic, telemetry events | platform-neutral (also builds on Linux) |
| **StudIpPlatform** | Auth (AppAuth + Keychain), persistence (Core Data), background sync and local notifications, File Provider support, Spotlight, OpenMensa, telemetry client | iOS; implements the protocols from `StudIpCore` |

Each package carries a `README.md` of its own with the same boundary in short.

Layering (no cycles):

```
App / Feature  →  UI  →  Domain (Core)  →  Data  →  Infrastructure
```

Module rules:

- Feature code never imports other feature code.
- `StudIpUI` imports only `StudIpCore` – no auth or persistence details.
- `StudIpCore` knows no persistence detail; Core Data lives in `StudIpPlatform`.

In depth, including external systems and data flow:
[`Architektur.md`](Architektur.md).

---

### JSON:API client and sync

- The JSON:API client is an `actor`, used via `async/await`. Header:
  `Accept: application/vnd.api+json`.
- **Delta sync** via `filter[updated_since]=<ISO8601>` from the last successful
  sync. If a server rejects the filter, the app remembers this per site and
  resource (`SyncCapabilityStore`) and fetches in full.
- At least once a day announcements, events and messages are fetched in full;
  only when every part succeeds are items deleted on the server removed locally.
- Missing resources on a site hide the related UI instead of failing.
- Error model: one `JsonApiError`; retry and backoff live in the sync layer.

### Usage statistics

The Matomo client (`MatomoClient`, `MatomoEvent`) is wired to
`MatomoMockClient`, which keeps events locally and sends nothing. The opt-in in
Settings is hidden for good (`SettingsView.showsUsageStatistics`). The app does
not read a Matomo target from a site's Discovery.

---

### Tests

| Command | Content |
|---|---|
| `./scripts/check.sh` | every check at once |
| `./scripts/check.sh --guards` | structural guards only (seconds) |
| `./scripts/check.sh --tests` | tests only |
| `swift test` in a package folder | tests of that SPM package |
| ⌘U in Xcode, scheme `StudApp-Dev` | app tests, test plan `UnitAndSnapshot` |
| `swiftlint`, `swiftformat --lint .` | style (read-only), same bar as CI |

Test plans in `TestPlans/`: `UnitAndSnapshot` and `AccessibilityAudit`.
Snapshot reference images are stored with Git LFS (`git lfs pull`).

`scripts/check.sh` is the gate a change has to pass: lint, all package tests with coverage, the simulator test plan,
structural guards (toolchain pins, web-view navigation, personal data logged
`privacy: .public`, missing texts in the catalogues, with a self-test), the StudIpPlatform and StudIpUI
package tests on the simulator (`swift test` on macOS compiles every
`#if os(iOS)` test away).

- **Property tests** (`PropertyTesting.swift`: seeded generator, fixed
  seeds, no dependency) cover the HTML sanitizer (fixpoint, browser-style
  oracle, runtime budget), link/image policies, the iCalendar export, the
  timetable projection, Blubber paging with equal timestamps, delta stamps
  and file names.
- **Coverage:** `scripts/coverage.sh` reports line coverage per package
  (`swift test --enable-code-coverage` + `llvm-cov`, and `xccov` for the
  simulator run); the check run fails when a value drops below
  `scripts/coverage-minimum.txt`.

### Continuous integration

`.github/workflows/ci.yml` runs on pull requests and pushes to `main` and
`release/**`: SPDX check (every `.swift` file carries
`SPDX-License-Identifier: GPL-3.0-or-later`, every SPDX header points to
`SUPPLEMENTAL-TERMS.txt`), DCO check (every commit signed
off), lint with the structural guards, Linux tests of `StudIpCore`, and on macOS
`./scripts/check.sh --tests`, the Release build and the DocC build.
The accessibility audit and the iPad tests run in a job of their own.

---

### Conventions

- Thin views, logic in view models and services; strict module boundaries.
- No hard-coded user-facing strings – all strings live in
  `Localizable.xcstrings` (German and English).
- Every source file starts with the SPDX identifier, the copyright line and,
  right after it,
  `Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt`
  (checked by `scripts/check.sh` and CI).
- No secrets in git – tokens live in the Keychain; your own values for a
  test instance belong into an unshared copy of the scheme.
- Comments describe the current code, in English, without planning references.
- Accessibility (WCAG 2.2 AA) and TLS (1.3 preferred, 1.2 minimum) are hard
  requirements.

### Accessibility (WCAG 2.2 AA)

Every screen supports VoiceOver, Dynamic Type, Reduce Motion, Reduce
Transparency and increased contrast; status is never conveyed by colour alone.
SwiftUI previews cover the mandatory states (empty, loading, loaded, error,
dark, large Dynamic Type, reduce motion).

### Security and privacy (short)

- OAuth 2.0 as a public client with PKCE – no client secret in the binary.
- HTTPS only (TLS 1.3 preferred, 1.2 minimum); no personal data in logs or URLs.
- The server decides on permissions – the UI only hides actions.
- No external trackers or advertising SDKs.

Vulnerability reporting: [`../../SECURITY.md`](../../SECURITY.md).
