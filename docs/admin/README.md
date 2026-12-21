# Betrieb an der Hochschule

**Deutsch** · [English](#english)

> **Zielgruppe:** Stud.IP-Administration und Hochschul-IT.

Die iOS-App Stud.App verbindet sich mit dem
Stud.IP einer Hochschule, sobald dort das Stud.IP-Plugin **`app-connect`**
installiert und aktiviert ist. Weitere Einrichtung in der App oder bei einem
zentralen Dienst ist nicht nötig – es gibt keinen zentralen Dienst.

## Was `app-connect` bereitstellt

- den OAuth2-Client der App (öffentlicher Client, PKCE S256, kein Secret),
  den das Plugin beim Aktivieren selbst anlegt,
- die Discovery-Route `GET /jsonapi.php/v1/app-connect/discovery` mit
  öffentlichen Angaben zum Standort,
- die Feature-Registry: welche App-Funktionen der Standort anbietet,
- Branding, Links, Mensa-Quelle und optional die Nutzungsstatistik über das
  Matomo der Hochschule,
- optional die Orte von Veranstaltungsterminen (Feature `eventPlaces`): Räume
  mit Koordinaten und Link zum Raumfinder der Hochschule, die die App als Karte
  oder im Browser öffnet.

Die Feature-Registry entscheidet nur über die Anzeige in der App. Den Zugriff
regeln weiterhin die Berechtigungen im Stud.IP.

## Voraussetzungen

- Stud.IP ab Version 6.0 mit aktivierter JSON:API
- HTTPS, TLS 1.3 empfohlen (mindestens TLS 1.2)
- `root`-Zugang für Installation und Konfiguration des Plugins

## Installation und Konfiguration

Installation, Konfiguration, Betrieb und Deinstallation sind im Repository
`app-connect` beschrieben (Ordner `docs/admin/`). Dort steht auch ein
Textbaustein für die Datenschutzerklärung der Hochschule.

## English

> **Audience:** Stud.IP administrators and university IT.

The iOS app Stud.App connects to a
university's Stud.IP as soon as the Stud.IP plugin **`app-connect`** is
installed and enabled there. No further setup in the app or with a central
service is needed – there is no central service.

### What `app-connect` provides

- the app's OAuth2 client (public client, PKCE S256, no secret), created by the
  plugin when it is enabled,
- the Discovery route `GET /jsonapi.php/v1/app-connect/discovery` with public
  information about the site,
- the feature registry: which app features the site offers,
- branding, links, canteen source and optional usage statistics via the
  university's own Matomo,
- optionally the places of course dates (feature `eventPlaces`): rooms with
  coordinates and a link to the university's room finder, which the app opens
  as a map or in the browser.

The feature registry only controls what the app displays. Access remains
governed by Stud.IP permissions.

### Requirements

- Stud.IP 6.0 or later with the JSON:API enabled
- HTTPS, TLS 1.3 recommended (TLS 1.2 minimum)
- `root` access to install and configure the plugin

### Installation and configuration

Installation, configuration, operation and removal are documented in the
`app-connect` repository (folder `docs/admin/`). It also contains a text module
for the university's privacy policy.
