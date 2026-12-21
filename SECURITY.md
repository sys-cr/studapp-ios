# Sicherheitsrichtlinie

**Deutsch** · [English](#english)

## Unterstützte Versionen

Sicherheitskorrekturen gibt es für die Version, die gerade im App Store steht.
Ältere Versionen bekommen keine Korrekturen.

## Eine Schwachstelle melden

Bitte melde Sicherheitsprobleme **vertraulich**, nicht in öffentlichen Issues
oder Pull Requests:

- über die **private Schwachstellenmeldung von GitHub**: Reiter *Security*
  dieses Repositories → *Report a vulnerability* (GitHub Security Advisories),
- falls GitHub nicht in Frage kommt, an <admin@studapp2.de>.

Bitte nenne die betroffene Version, die Schritte zur Reproduktion und die
Auswirkung, die du erwartest. Wir bestätigen Meldungen möglichst innerhalb von
72 Stunden. Abgestimmte Veröffentlichung ist willkommen; den Zeitpunkt
vereinbaren wir mit dir.

## Umfang

- OAuth-2.0-/PKCE-Ablauf und Umgang mit Tokens
- Nutzung des Keychain und Schutz lokaler Daten
- Prüfung der Antworten von JSON:API und Discovery
- TLS-Einstellungen (TLS 1.3 bevorzugt, TLS 1.2 Mindestversion)
- Trennung der Daten von File-Provider und Widget (App-Gruppe)
- Sicherheit gegen Data Races

Schwachstellen in Stud.IP selbst oder im Plugin `app-connect` gehören zum
jeweiligen Projekt; im Zweifel melde sie hier, wir leiten weiter.

Nicht im Umfang (dafür bitte ein gewöhnliches Issue):

- Fehler in der Oberfläche
- Abstürze bei ungewöhnlichen, aber harmlosen Eingaben
- Beschädigung der lokalen Datenbank durch Eingriffe von außen

## Dank

Wer eine Schwachstelle verantwortungsvoll meldet, wird auf Wunsch in den
Release-Notes der Korrektur genannt.

## English

### Supported versions

Security fixes are provided for the version currently published in the App
Store. Older versions do not receive patches.

### Reporting a vulnerability

Please report security issues **privately**, not in public issues or pull
requests:

- Use **GitHub private vulnerability reporting**: *Security* tab of this
  repository → *Report a vulnerability* (GitHub security advisories).
- If you cannot use GitHub, write to <admin@studapp2.de>.

Please include the affected version, steps to reproduce and the impact you
expect. We aim to acknowledge reports within 72 hours. Coordinated
vulnerability disclosure is welcome; we agree on a publication date with you.

### Scope

- OAuth 2.0 / PKCE flow and token handling
- Keychain usage and local data protection
- Validation of JSON:API and Discovery responses
- TLS configuration (TLS 1.3 preferred, TLS 1.2 minimum)
- File Provider and widget data isolation (app group)
- Data-race safety

Vulnerabilities in Stud.IP itself or in the `app-connect` plugin belong to the
respective project; if in doubt, report here and we will forward the report.

Out of scope (please open a regular issue):

- UI bugs
- Crashes on unusual but harmless input
- Local database corruption caused by external interference

### Acknowledgements

Anyone who reports a vulnerability responsibly is credited in the release notes
of the fix, if they wish.
