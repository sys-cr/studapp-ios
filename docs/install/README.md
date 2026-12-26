# Aus dem Quelltext bauen und starten

**Deutsch** · [English](#english)

> **Zielgruppe:** Entwicklerinnen und Entwickler, die die iOS-App lokal aus dem
> Quelltext bauen und im Simulator starten wollen.

Die App Stud.App ist ein nativer iOS-Client
(Swift, SwiftUI, ab iOS 17). Der Quellbaum baut mit Xcode und dem Swift
Package Manager.

---

## Voraussetzungen

| Voraussetzung | Hinweis |
|---|---|
| macOS | aktuelle Version, kompatibel mit der verwendeten Xcode-Version. |
| **Xcode 26 oder neuer** | geprüft mit Xcode 27. Der Code nutzt Schnittstellen aus dem SDK von iOS 26 und baut im Sprachmodus Swift 5. |
| Git LFS | für die Referenzbilder der Snapshot-Tests: `git lfs install && git lfs pull`. |
| Simulator ab iOS 17 | installierbar über „Einstellungen → Plattformen“ in Xcode. |
| Apple-Developer-Konto | nur für echte Geräte nötig; für den Simulator nicht erforderlich. |

---

## Schritt 1 – Repository holen

```bash
git clone https://github.com/sys-cr/studapp-ios.git
cd studapp-ios
```

## Schritt 2 – In Xcode öffnen, bauen, starten

```bash
open Stud.App.xcodeproj      # oder: xed .
```

- **Schema:** `StudApp-Dev` (Debug) oder `StudApp`
- **Ziel:** ein iOS-17+-Simulator (z. B. iPhone 16 Pro)
- **⌘R** zum Bauen und Starten.

Die SPM-Pakete unter `Packages/` (`StudIpCore`, `StudIpUI`, `StudIpPlatform`)
werden automatisch aufgelöst und gebaut.

Für ein echtes Gerät stehen Team-ID, eigene Bundle-ID und eigene App Group in
`Config/Signing.local.xcconfig`; das Projekt enthält kein Team, und Git
ignoriert diese Datei. Die drei Zeilen und ihre Grenzen beschreibt das
Entwickler-Handbuch [`../dev/README.md`](../dev/README.md).

---

## Anmelden

Die App enthält keine Liste von Hochschulen. Auf dem Verbinden-Bildschirm
scannst du den QR-Code aus *Profil → Einstellungen → Stud.App Verbindung* in
Stud.IP (der Kopplungscode meldet die App ohne Passwort an) oder gibst die
Adresse des Stud.IP ein und meldest dich in einem Browser-Sheet an (OAuth 2.0
mit PKCE). Liegt Stud.IP unter einem Pfad, gehört er zur Adresse
(`example.org/studip`). In beiden Fällen zeigt die App zuerst Name und Adresse
der Hochschule zur Bestätigung.

Verbinden lässt sich eine Hochschule, sobald ihr Stud.IP das Plugin
`app-connect` nutzt; das Plugin liefert alles Standortspezifische. Einen
Connect-Link testest du im Simulator so (für eine Instanz unter einem Pfad mit
`&path=%2Fstudip`):

```bash
xcrun simctl openurl booted 'de.studapp2.open:/connect?host=localhost%3A8062&p=<code>'
```

## Lokales Stud.IP

Die App enthält keine Standortdaten. Für eine eigene Testinstanz (Stud.IP ab
6.0) gibt es zwei Variablen:

| Variable | Bedeutung |
|---|---|
| `STUDIP_BASE_URL_DEV` | Adresse der Instanz, im geteilten Schema als Beispiel `http://localhost:8062` |
| `OAUTH2_CLIENT_ID_DEV` | optional: OAuth2-Client der Instanz, nur ohne `app-connect` |

Die App liest `STUDIP_BASE_URL_DEV` und `OAUTH2_CLIENT_ID_DEV` im Debug-Build
aus der Umgebung des Xcode-Schemas und bietet auf dem Verbinden-Bildschirm
„Lokale Testinstanz“ an. Mit installiertem `app-connect` wird die Instanz wie
jede andere über ihre Discovery verbunden; ohne Plugin nutzt die App
`OAUTH2_CLIENT_ID_DEV` und die OAuth2-Endpunkte des Kerns (nur
Browser-Anmeldung). `http` ist nur für `localhost` und `127.0.0.1` erlaubt. Das geteilte Schema `StudApp-Dev` enthält nur ein Beispiel
(Port 8062). Läuft dein Stud.IP auf einem anderen Port oder Host, unter einem
Pfad (`https://example.org/studip`) oder mit einem anderen OAuth-Client, dupliziere das Schema (Product → Scheme → Manage Schemes,
„Shared“ aus) und trage dort deine Werte ein. So bleibt nichts Lokales im Repo.
Die App merkt sich die zuletzt gesehenen Werte auch für Starts ohne Xcode.

Zum OAuth2-Client der Instanz und zu Gerätetests siehe das Entwickler-Handbuch
[`../dev/README.md`](../dev/README.md).

---

## Keine Geheimnisse im Repository

- Tokens liegen ausschließlich in der **Keychain**.
- OAuth-Clients sind **öffentliche Clients mit PKCE** – es gibt **kein**
  Client-Secret im Binary.
- Signaturmaterial und die eigene Team-ID bleiben lokal.

Weiterlesen: [`../dev/README.md`](../dev/README.md),
[`../../README.md`](../../README.md).

## English

> **Audience:** developers who want to build the iOS app locally from source and
> run it in the simulator.

The app Stud.App is a native iOS client
(Swift, SwiftUI, iOS 17 or later). The source tree builds with Xcode and the
Swift Package Manager.

---

### Prerequisites

| Requirement | Note |
|---|---|
| macOS | recent version, compatible with the Xcode version you use. |
| **Xcode 26 or later** | tested with Xcode 27. The code uses interfaces of the iOS 26 SDK and builds in Swift 5 language mode. |
| Git LFS | for the reference images of the snapshot tests: `git lfs install && git lfs pull`. |
| Simulator with iOS 17 or later | installable via "Settings → Platforms" in Xcode. |
| Apple developer account | only needed to install on real devices; not required for the simulator. |

---

### Step 1 – Get the repository

```bash
git clone https://github.com/sys-cr/studapp-ios.git
cd studapp-ios
```

### Step 2 – Open in Xcode, build, run

```bash
open Stud.App.xcodeproj      # or: xed .
```

- **Scheme:** `StudApp-Dev` (Debug) or `StudApp`
- **Destination:** an iOS 17+ simulator (e.g. iPhone 16 Pro)
- **⌘R** to build and run.

The SPM packages under `Packages/` (`StudIpCore`, `StudIpUI`, `StudIpPlatform`)
are resolved and built automatically.

For a real device, put your team ID, a bundle ID and an app group of your own
into `Config/Signing.local.xcconfig`; the project ships without a team, and Git
ignores that file. The developer guide
[`../dev/README.md`](../dev/README.md#english) lists the three lines and their
limits.

---

### Sign in

The app contains no list of universities. On the connect screen, scan the QR
code from *Profile → Settings → Stud.App connection* in Stud.IP (the pairing
code signs the app in without a password) or enter the address of the Stud.IP
and sign in in a browser sheet (OAuth 2.0 with PKCE). When Stud.IP is installed
below a path, the path is part of the address (`example.org/studip`). Either
way the app shows the university's name and address for confirmation first.

A university can be connected once its Stud.IP runs the plugin `app-connect`;
the plugin provides everything site-specific. A connect link can be tested in
the simulator (for an instance below a path add `&path=%2Fstudip`):

```bash
xcrun simctl openurl booted 'de.studapp2.open:/connect?host=localhost%3A8062&p=<code>'
```

### Local Stud.IP

The app contains no site data. For a test instance of your own (Stud.IP 6.0 or
later) there are two variables:

| Variable | Meaning |
|---|---|
| `STUDIP_BASE_URL_DEV` | address of the instance, in the shared scheme as an example `http://localhost:8062` |
| `OAUTH2_CLIENT_ID_DEV` | optional: OAuth2 client of the instance, only without `app-connect` |

In debug builds the app reads `STUDIP_BASE_URL_DEV` and `OAUTH2_CLIENT_ID_DEV`
from the environment of the Xcode scheme and offers "Local test instance" on the
connect screen. With `app-connect` installed the instance is connected through
its Discovery like any other; without the plugin the app falls back to
`OAUTH2_CLIENT_ID_DEV` and the core OAuth2 endpoints (browser sign-in only).
Plain `http` is accepted only for `localhost` and `127.0.0.1`. The shared scheme `StudApp-Dev` carries only an
example (port 8062). If your Stud.IP runs on another port or host, below a path
(`https://example.org/studip`) or uses a different OAuth client, duplicate the scheme (Product → Scheme → Manage
Schemes, "Shared" off) and enter your values there, so nothing local ends up
in the repo. The app remembers the last values for launches without Xcode.

See the developer guide [`../dev/README.md#english`](../dev/README.md#english)
for the OAuth2 client of the instance and device tests.

---

### No secrets in the repository

- Tokens are stored exclusively in the **Keychain**.
- OAuth clients are **public clients with PKCE** – there is **no** client secret
  in the binary.
- Signing material and your team ID stay local.

Further reading: [`../dev/README.md#english`](../dev/README.md#english),
[`../../README.md`](../../README.md).
