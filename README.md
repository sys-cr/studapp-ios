# Stud.App – iOS

**Deutsch** · [English](#english)

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSES/GPL-3.0-or-later.txt)

Stud.App ist eine kostenlose, quelloffene native App für die Lernplattform
Stud.IP, für iOS und Android. Sie verbindet sich ausschließlich mit der
Stud.IP-Instanz der eigenen Hochschule, über die JSON:API mit OAuth 2.0 und
PKCE. Alles Standortspezifische – Anmelde-Client, Erscheinungsbild, Links und
verfügbare Funktionen – liefert das Stud.IP-Plugin `app-connect`. Es gibt
keinen zentralen Server, kein Konto, kein Tracking und keine Käufe.

## Funktionen

Veranstaltungen, Stundenplan und Termine, Dateien mit Einbindung in die
Dateien-App und Dokumentenscanner, Ankündigungen, Nachrichten, Blubber-Chat,
Forum, Courseware, Mensa-Speiseplan, Widgets und Systemsuche. Welche Funktionen
erscheinen, entscheidet die jeweilige Hochschule.

## Voraussetzungen

- Xcode 26 oder neuer (geprüft mit Xcode 27)
- Simulator oder Gerät mit iOS 17 oder neuer
- Für die Snapshot-Tests ein Simulator mit iOS 27.2 oder einer neueren
  27er-Version; auf anderen scheitern sie mit einem Hinweis darauf
- Eine Stud.IP-Instanz (6.0 oder neuer) mit aktiviertem `app-connect`, am besten
  1.3.1 oder neuer: Erst damit lässt sich das Forum für die App einschalten

## Bauen und testen

```bash
git lfs install && git lfs pull # Referenzbilder der Snapshot-Tests
open Stud.App.xcodeproj         # Schema StudApp-Dev, Simulator ab iOS 17, ⌘R
./scripts/check.sh              # alle Prüfungen und Tests
```

Für ein echtes Gerät trägst du dein Entwicklerteam und eigene Kennungen in eine
lokale Datei ein; das Projekt bringt kein Team mit. Einzelheiten:
[`docs/install`](docs/install/README.md).

## Aufbau

```
App/            Kompositionswurzel, Schale, Feature-Ordner
Packages/
  StudIpCore/     Domäne, JSON:API, Standortverzeichnis, Sync-Logik (plattformneutral)
  StudIpPlatform/ Anmeldung, Persistenz, Hintergrund-Sync, File-Provider, Spotlight
  StudIpUI/       Design-System und Komponenten
Extensions/     Widgets, File-Provider
Config/         Info.plist-Dateien und Entitlements
docs/           Anwender-, Installations-, Entwickler- und Betreiberdokumentation
legal/          Lizenztexte eingebundener Komponenten
```

## Dokumentation

| Für wen | Handbuch |
|---|---|
| Anwenderinnen und Anwender | [`docs/user`](docs/user/README.md) · [`docs/user`](docs/user/README.md#english) |
| Entwicklung | [`docs/dev`](docs/dev/README.md) · [`docs/dev`](docs/dev/README.md#english) |
| Aus dem Quellcode bauen | [`docs/install`](docs/install/README.md) · [`docs/install`](docs/install/README.md#english) |
| Hochschul-Administration | [`docs/admin`](docs/admin/README.md) · [`docs/admin`](docs/admin/README.md#english) |

Jedes SPM-Paket trägt zusätzlich ein eigenes README mit seiner Abgrenzung.

## Verwandte Repositories

| Repository | Zweck |
|---|---|
| `studapp-ios` | iOS-App (Swift, SwiftUI) |
| `studapp-android` | Android-App (Kotlin, Jetpack Compose) |
| `app-connect` | Stud.IP-Plugin mit Discovery, Feature-Registry und OAuth2-Client |

## Mitmachen

Beiträge sind willkommen; bitte lies [`CONTRIBUTING.md`](CONTRIBUTING.md). Jeder
Commit braucht eine `Signed-off-by`-Zeile (Developer Certificate of Origin 1.1).

## Autor

Entwickelt von **Bodo Steffen** – Quellcode:
<https://github.com/sys-cr/studapp-ios>

## Sicherheit

Schwachstellen bitte vertraulich melden, wie in [`SECURITY.md`](SECURITY.md)
beschrieben.

## Lizenz

GNU GPL-3.0-or-later **mit Zusatzbedingungen nach Abschnitt 7** (siehe
[`LICENSES/GPL-3.0-or-later.txt`](LICENSES/GPL-3.0-or-later.txt) und
[`SUPPLEMENTAL-TERMS.txt`](SUPPLEMENTAL-TERMS.txt)) und mit einer zusätzlichen Erlaubnis für die
Verbreitung über den App Store und TestFlight, siehe [`LICENSE.STORE-EXCEPTION.md`](LICENSE.STORE-EXCEPTION.md).
Die Dokumentation steht unter denselben Bedingungen.

Die Zusatzbedingungen verlangen, dass die rechtlichen Hinweise der App
(„Appropriate Legal Notices“ der GPL) die Nennung „Stud.App von Bodo Steffen“
und den Lizenzhinweis behalten, auch in geänderten oder eingebetteten Fassungen;
Wortlaut, Ort und Gestaltung sind frei. Geänderte Fassungen sind als solche zu
kennzeichnen. Stud.App zeigt die Hinweise unter **Einstellungen → Über**: Autor und
Copyright, die Lizenz mit ihren Zusatzbedingungen, das Recht zur Weitergabe,
den Ausschluss der Gewährleistung und die mitgelieferten Lizenztexte.

Fremdkomponenten und ihre Lizenzen: [`THIRD-PARTY-NOTICES`](THIRD-PARTY-NOTICES).
Beiträge: [`CONTRIBUTING.md`](CONTRIBUTING.md). Sicherheitsmeldungen:
[`SECURITY.md`](SECURITY.md).

## English

Stud.App is a free, open-source native app for the Stud.IP learning platform
on iOS and Android. It connects only to the Stud.IP instance of your
university, using the JSON:API with OAuth 2.0 and PKCE. Everything
site-specific – sign-in client, branding, links and available features – is
provided by the Stud.IP plugin `app-connect`. There is no central server, no
account, no tracking and no in-app purchase.

### Features

Courses, timetable and events, files with Files app integration and document
scanner, announcements, messages, Blubber chat, forum, Courseware, canteen menu,
widgets and system search. The set of features depends on what your university
enables.

### Requirements

- Xcode 26 or later (tested with Xcode 27)
- Simulator or device with iOS 17 or later
- For the snapshot tests a simulator with iOS 27.2 or a later 27 release; on
  others they fail and say so
- A Stud.IP instance (6.0 or later) with `app-connect` enabled, ideally 1.3.1 or
  later: only then can the forum be switched on for the app

### Build and test

```bash
git lfs install && git lfs pull # reference images of the snapshot tests
open Stud.App.xcodeproj         # scheme StudApp-Dev, iOS 17+ simulator, ⌘R
./scripts/check.sh              # every check and test
```

For a real device, put your development team and identifiers of your own into a
local file; the project ships without a team. Details: [`docs/install`](docs/install/README.md#english).

### Structure

```
App/            composition root, shell, feature folders
Packages/
  StudIpCore/     domain, JSON:API, org directory, sync logic (platform-neutral)
  StudIpPlatform/ auth, persistence, background sync, file provider, Spotlight
  StudIpUI/       design system and components
Extensions/     widgets, file provider
Config/         Info.plist files and entitlements
docs/           user, install, developer and administrator documentation
legal/          license texts of bundled components
```

### Documentation

| Audience | Guide |
|---|---|
| Users | [`docs/user`](docs/user/README.md) · [`docs/user`](docs/user/README.md#english) |
| Developers | [`docs/dev`](docs/dev/README.md) · [`docs/dev`](docs/dev/README.md#english) |
| Building from source | [`docs/install`](docs/install/README.md) · [`docs/install`](docs/install/README.md#english) |
| University administrators | [`docs/admin`](docs/admin/README.md) · [`docs/admin`](docs/admin/README.md#english) |

Each SPM package also carries a README of its own with its boundary.

### Related repositories

| Repository | Purpose |
|---|---|
| `studapp-ios` | iOS app (Swift, SwiftUI) |
| `studapp-android` | Android app (Kotlin, Jetpack Compose) |
| `app-connect` | Stud.IP plugin providing discovery, feature registry and OAuth2 client |

### Contributing

Contributions are welcome. Please read [`CONTRIBUTING.md`](CONTRIBUTING.md).
Every commit needs a `Signed-off-by` line (Developer Certificate of Origin 1.1).

### Author

Developed by **Bodo Steffen** – source code:
<https://github.com/sys-cr/studapp-ios>

### Security

Please report vulnerabilities privately as described in [`SECURITY.md`](SECURITY.md).

### License

GNU GPL-3.0-or-later **with additional terms under section 7** (see
[`LICENSES/GPL-3.0-or-later.txt`](LICENSES/GPL-3.0-or-later.txt) and
[`SUPPLEMENTAL-TERMS.txt`](SUPPLEMENTAL-TERMS.txt)) and with an additional permission for
distribution through the App Store and TestFlight, see [`LICENSE.STORE-EXCEPTION.md`](LICENSE.STORE-EXCEPTION.md).
Documentation is licensed under the same terms.

The additional terms require the app's legal notices (the GPL's "Appropriate
Legal Notices") to keep the attribution "Stud.App by Bodo Steffen" and the
license notice, also in modified or embedded versions; wording, place and
design are free. Modified versions must be marked as such. Stud.App shows the
notices in **Settings → About**: author and copyright, the license with its
additional terms, the right to convey, the absence of warranty and the bundled
license texts.

Third-party components and their licenses: [`THIRD-PARTY-NOTICES`](THIRD-PARTY-NOTICES).
Contributions: see [`CONTRIBUTING.md`](CONTRIBUTING.md). Security reports: see
[`SECURITY.md`](SECURITY.md).
