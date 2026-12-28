# Mitmachen

**Deutsch** · [English](#english)

Danke für dein Interesse an Stud.App für iOS.

## Verhaltensregeln

Das Projekt folgt dem
[Contributor Covenant](https://www.contributor-covenant.org/version/2/1/code_of_conduct/)
in Version 2.1: respektvoll, konstruktiv, inklusiv.

## Einstieg

Werkzeuge, Versionen, das Signieren mit einem eigenen Entwicklerteam und eine
lokale Stud.IP-Testinstanz beschreibt
[`docs/dev/README.md`](docs/dev/README.md).

## Ablauf

1. Lege ein Issue an, das die Änderung beschreibt (oder nimm eines mit
   `good first issue` oder `help wanted`).
2. Zweig von `main` ab: `feature/<kurzname>` oder `fix/<kurzname>`. Releases
   werden auf `release/X.Y` stabilisiert, dringende Korrekturen auf
   `hotfix/X.Y.Z-<kurzname>`.
3. Tests und Dokumentation gehören in denselben Pull Request.
4. Alle Pflichtprüfungen müssen grün sein: SPDX, DCO, Lint und
   Tests.
5. Bitte um ein Review. Vor dem Merge braucht es mindestens eine Zustimmung.

## Commit-Nachrichten

[Conventional Commits](https://www.conventionalcommits.org/):
`<typ>(<bereich>): <kurze Beschreibung>` mit den Typen `feat`, `fix`, `docs`,
`refactor`, `test`, `chore`, `perf`; Bereiche etwa `json-api`, `auth`, `sync`,
`ui`, `courses`, `files`, `messages`, `widgets`, `tests`.

## Developer Certificate of Origin

Jeder Commit wird signiert (`git commit -s`). Mit der Signatur bestätigst du das
[Developer Certificate of Origin 1.1](https://developercertificate.org). Eine
Contributor License Agreement (CLA) gibt es nicht.

## Tests

- Unit-Tests in jedem SPM-Paket (`swift test`); App-, Snapshot- und
  Barrierefreiheits-Tests über die Testpläne in Xcode. `./scripts/check.sh`
  führt alle Prüfungen auf einmal aus.
- Neue Funktionen kommen mit Tests; kritische Pfade (OAuth2, JSON:API-Decoding,
  Sync) zuerst mit Test.
- Die Referenzbilder der Snapshots liegen in Git LFS (`git lfs pull`). Sie
  gelten für iOS 27 ab 27.2; auf anderen Versionen scheitern die
  Snapshot-Tests mit einem Hinweis darauf.

## Code-Stil

- Swift 5.9, strikte Nebenläufigkeit auf `targeted`; Actor-Isolation ausdrücklich
  hinschreiben.
- SwiftLint und SwiftFormat (`swiftlint`, `swiftformat .`); die zyklomatische
  Komplexität ist die harte Grenze (höchstens 10), Längenregeln sind Richtwerte.
- Höchstens vier Kontrollstrukturen ineinander und ein begrenzter Leseaufwand je
  Funktion; `scripts/check-nesting.py` prüft beides.
- Ein Haupttyp je Datei; der Dateiname entspricht dem Haupttyp.
- Jede Quelldatei beginnt mit `SPDX-License-Identifier: GPL-3.0-or-later`, der
  Copyright-Zeile und der Zeile
  `Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt`.
- Alle Texte der Oberfläche stehen in `Localizable.xcstrings`, deutsch und
  englisch.
- Kommentare sind englisch und beschreiben den Code, wie er ist.

## Was eine Hochschulseite liefert

Alles Standortspezifische kommt aus der `app-connect`-Antwort der Hochschule.
Die App behandelt diese Werte als Eingabe, nicht als Wahrheit:

- **Adressen.** Jede Adresse aus einer Server-Antwort, die geöffnet oder an
  eine andere App weitergegeben wird, muss den Host nennen, mit dem die App
  verbunden ist (`JsonApiClient+WebLogin`, `JsonApiClient+IcalKey`). Eine
  Adresse von einem anderen Host wird verworfen; wo es einen eigenen Weg gibt,
  tritt der an ihre Stelle.
- **Routen.** Die Routen der Plugin-Funktionen stehen fest im Code (etwa
  `IcalKeyCapability.route`), nicht in der Discovery-Antwort. Wer das ändert,
  übernimmt damit die Prüfung, die Android in `DiscoveryParser.ROUTE` führt:
  ein relativer Pfad in Kleinbuchstaben, kein Punkt, kein Doppelpunkt, kein
  Schema, keine Abfrage, kein `..`.
- **Kein Absturz aus Standortdaten.** Werte aus der Discovery werden geworfen,
  nicht mit `precondition` geprüft: Eine fehlerhafte Antwort beendet die
  Anmeldung mit einer Meldung, nicht den Prozess.

## Dokumentation

Was Anwenderinnen und Anwender sehen, wird in `CHANGELOG.md` oben unter der
nächsten Version vermerkt; fehlt der Abschnitt, lege ihn als *Unveröffentlicht*
an. Was sich in der App ausprobieren lässt, bekommt einen Fall in
[`TESTCASES.md`](TESTCASES.md#pflege), und beide Einträge verweisen aufeinander.
Geänderte Funktionen ziehen das Anwender-Handbuch nach
(`docs/user/`), geänderter Aufbau oder Build die Dateien unter
`docs/dev/`. Der DocC-Build läuft ohne Warnungen – ein Link auf ein
Symbol, das es nicht gibt, lässt ihn scheitern.

## Lizenz der Beiträge

Beiträge werden unter GPL-3.0-or-later mit den Zusatzbedingungen nach Abschnitt 7
in [`SUPPLEMENTAL-TERMS.txt`](SUPPLEMENTAL-TERMS.txt) und der zusätzlichen Erlaubnis
für den Store-Vertrieb in [`LICENSE.STORE-EXCEPTION.md`](LICENSE.STORE-EXCEPTION.md)
angenommen. Die Dokumentation steht unter denselben Bedingungen. Beiträge unter
inkompatiblen Lizenzen können nicht angenommen werden. Die rechtlichen Hinweise
unter **Einstellungen → Über** behalten die Nennung „Stud.App von Bodo Steffen“ und
den Lizenzhinweis; ein Beitrag darf sie umformulieren und verschieben, solange
die Nennung zutrifft.

## Sicherheit

Schwachstellen bitte vertraulich melden, wie in [`SECURITY.md`](SECURITY.md)
beschrieben – nicht in öffentlichen Issues.

## English

Thanks for your interest in Stud.App for iOS.

### Code of conduct

The project follows the
[Contributor Covenant](https://www.contributor-covenant.org/version/2/1/code_of_conduct/)
v2.1: respectful, constructive, inclusive.

### Getting started

See [`docs/dev/README.md#english`](docs/dev/README.md#english) for tools,
versions, signing with your own development team and a local Stud.IP test
instance.

### Workflow

1. Open an issue describing the change (or pick one labelled
   `good first issue` or `help wanted`).
2. Create a branch from `main`: `feature/<short-name>` or `fix/<short-name>`.
   Releases are stabilised on `release/X.Y`, urgent fixes on
   `hotfix/X.Y.Z-<short-name>`.
3. Add tests and documentation in the same pull request.
4. Make sure all required checks pass: SPDX, DCO, lint and
   tests.
5. Request a review. At least one approval is required before merge.

### Commit messages

[Conventional Commits](https://www.conventionalcommits.org/):
`<type>(<scope>): <short description>` with the types `feat`, `fix`, `docs`,
`refactor`, `test`, `chore`, `perf`; scopes such as `json-api`, `auth`, `sync`,
`ui`, `courses`, `files`, `messages`, `widgets`, `tests`.

### Developer Certificate of Origin

Every commit must be signed off (`git commit -s`). By signing off you certify
the [Developer Certificate of Origin 1.1](https://developercertificate.org).
There is no contributor license agreement (CLA).

### Tests

- Unit tests in each SPM package (`swift test`); app, snapshot and
  accessibility tests via the test plans in Xcode. `./scripts/check.sh` runs
  every check at once.
- New functionality ships with tests; critical paths (OAuth2, JSON:API
  decoding, sync) test-first.
- Snapshot reference images live in Git LFS (`git lfs pull`). They belong to
  iOS 27 from 27.2 on; on other versions the snapshot tests fail and say so.

### Code style

- Swift 5.9, strict concurrency `targeted`; actor isolation made explicit.
- SwiftLint and SwiftFormat (`swiftlint`, `swiftformat .`); cyclomatic complexity
  is the hard gate (at most 10), length rules are guidelines.
- At most four control structures inside each other and a limited reading effort
  per function; `scripts/check-nesting.py` checks both.
- One main type per file; the file name matches the main type.
- Every source file starts with
  `SPDX-License-Identifier: GPL-3.0-or-later`, the copyright line and the line
  `Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt`.
- All user-facing strings in `Localizable.xcstrings`, German and English.
- Comments are in English and describe the current code.

### What a university's site supplies

Everything site-specific arrives in the university's `app-connect` answer. The
app treats those values as input, not as truth:

- **Addresses.** Every address from a server answer that is opened or handed to
  another app has to name the host the app is signed in to
  (`JsonApiClient+WebLogin`, `JsonApiClient+IcalKey`). An address on another
  host is dropped; where the app has a way of its own, that takes its place.
- **Routes.** The plugin feature routes are fixed in code (for example
  `IcalKeyCapability.route`), not read from the discovery answer. Changing that
  means taking on the check Android keeps in `DiscoveryParser.ROUTE`: a
  relative path in lower case, no dot, no colon, no scheme, no query, no `..`.
- **No crash from site data.** Values from the discovery are thrown on, not
  checked with `precondition`: a faulty answer ends the sign-in with a
  message, not the process.

### Documentation

User-visible changes are recorded at the top of `CHANGELOG.md` under the next
version; if the section is missing, add it as *Unreleased*. What people can try
in the app gets a case in [`TESTCASES.md`](TESTCASES.md#maintaining), and both
entries point to each other. Changes
to features update the user guide (`docs/user/`); changes to
setup, build or architecture update `docs/dev/`. The DocC build
stays free of warnings – a link to a symbol that does not exist fails it.

### License of contributions

Contributions are accepted under GPL-3.0-or-later with the additional terms
under section 7 in [`SUPPLEMENTAL-TERMS.txt`](SUPPLEMENTAL-TERMS.txt) and the additional
permission for store distribution in [`LICENSE.STORE-EXCEPTION.md`](LICENSE.STORE-EXCEPTION.md).
Documentation is licensed under the same terms. Contributions under
incompatible licenses cannot be accepted. The legal notices in **Settings → About**
keep the attribution "Stud.App by Bodo Steffen" and the license notice; a
contribution may reword and move them as long as the attribution stays
accurate.

### Security

Please report vulnerabilities privately as described in
[`SECURITY.md`](SECURITY.md), not in public issues.
