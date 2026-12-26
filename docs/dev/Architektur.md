# Architektur – iOS-App

**Deutsch** · [English](#english)

Nativer iOS-Client für die Lernplattform Stud.IP (Swift 5.9, pure SwiftUI). Die
App spricht über **OAuth 2.0 (Authorization Code + PKCE, S256)** mit der
**JSON:API** der Hochschule. Nutzdaten bleiben lokal in Core Data. Es gibt
keinen zentralen Server: Standortspezifische Daten liefert das Stud.IP-Plugin
**`app-connect`** auf dem Stud.IP der Hochschule.

![Architektur-Skizze iOS](assets/architektur-de.svg)

---

## Schichten

Die logische Schichtung ist **zyklenfrei**; Pfeile bedeuten „hängt ab von“:

1. **App / Feature** – Einstieg und Screens (`App/Features/<Name>/`). Schlanke
   Views, keine Geschäftslogik.
2. **UI** – einzige Quelle für Buttons, Sheets, Karten, Leer-/Fehler-/
   Lade-Zustände, Design-Tokens und Theme. Feature-Code nutzt, baut nicht nach.
3. **Domain (Core)** – Entitäten, Feature-Flags, Rollenauflösung,
   Repository-Protokolle, plattformneutrale Sync-Logik.
4. **Data** – JSON:API-Client, Org-Verzeichnis, Auth, Persistenz. Implementiert
   die Repository-Protokolle der Domain.
5. **Infrastructure** – die Apple-Frameworks (URLSession, Core Data, Keychain,
   BackgroundTasks, UserNotifications, WidgetKit, File Provider, Core Spotlight).

---

## Module (SPM-Schnitt)

| Modul | Verantwortung | Plattform |
|---|---|---|
| **App-Target** (`de.studapp.ios2`) | App-Einstieg, Tab-Navigation, `App/Features/*`, Composition Root (`AppDependencies`) | iOS |
| **Extensions** | Widgets (`de.studapp.ios2.widgets`), File Provider (`de.studapp.ios2.fileprovider`); gemeinsame Daten über die App Group `group.de.studapp2.open` | iOS |
| **StudIpUI** | Design-Tokens, Theme, Barrierearm-Modus, alle `StudApp*`-Komponenten, Leer-/Fehler-/Lade-Zustände | iOS; importiert nur `StudIpCore` |
| **StudIpCore** | Domain-Entitäten, JSON:API-Client und Decoder, `OrgDirectoryClient`, Feature-Flags, Rollenauflösung, Repository-Protokolle, plattformneutrale Sync-Logik | plattformneutral |
| **StudIpPlatform** | AuthService (AppAuth + Keychain), PersistenceController (Core Data), Hintergrund-Sync und lokale Mitteilungen, File-Provider-Unterstützung, Spotlight, OpenMensa, Telemetrie-Client | iOS; implementiert die Protokolle aus `StudIpCore` |

### Modulregeln

- Feature-Code importiert **nie** anderen Feature-Code.
- `StudIpUI` importiert **nur** `StudIpCore` – keine Auth- oder
  Persistenzdetails.
- `StudIpCore` kennt **keine** Persistenzdetails (Core Data liegt in
  `StudIpPlatform`).

---

## Datenfluss

1. **Verbinden.** Die Person scannt den QR-Code der Seite „Stud.App Verbindung“
   in ihrem Stud.IP-Profil, öffnet einen Connect-Link
   (`de.studapp2.open:/connect?host=…[&path=…]&p=…`) oder gibt die Adresse ein.
   Liegt Stud.IP unter einem Pfad seines Hosts (`https://example.org/studip/`),
   tragen QR-Code und Link diesen Basispfad mit (Regeln im Vertrag
   [`contract/connect-link.md`](https://github.com/sys-cr/app-connect/blob/main/contract/connect-link.md) von `app-connect`, Abschnitt 3), und jede
   Adresse, die die App baut, beginnt mit `<Schema>://<Host><Basispfad>`. Die
   App lädt die Discovery von `app-connect`
   `GET <Basispfad>/jsonapi.php/v1/app-connect/discovery` (ohne Anmeldung, nur
   öffentliche Daten), prüft sie (`DiscoveryValidator`: Payload-Version, ein
   Ursprung für alle Endpunkte einschließlich des Token-Endpunkts des Plugins,
   alle Endpunkte unterhalb des Basispfads, Redirect-URI, PKCE S256) und bildet
   daraus den Organisations-Datensatz; seine ID sind Host und Basispfad
   (`example.org/studip`), für eine Instanz an der Wurzel wie bisher der Host
   allein. Verbunden wird erst, nachdem die Person Name und Adresse bestätigt
   hat.
   Der Datensatz liegt im Sitzungs-Snapshot (`SessionOrgDirectoryClient`) und
   wird bei jedem Kaltstart aus der Discovery aufgefrischt. Die App enthält
   keine Standortliste; DEBUG-Builds können eine lokale Testinstanz anbieten.
2. **Anmeldung.** Entweder löst die App den Kopplungscode aus dem QR-Code am
   Token-Endpunkt von `app-connect` ein
   (`grant_type=urn:studip:app-connect:pairing`, ohne Browser), oder OAuth 2.0
   Authorization Code mit PKCE (S256) läuft im System-Browser-Sheet
   (AppAuth-iOS), gefolgt von `POST /jsonapi.php/v1/app-connect/devices`, damit
   das Gerät in der Geräteliste der Person erscheint. Redirect-URI
   `de.studapp2.open:/oauth2/callback`. Tokens liegen in der Keychain
   (Service = Organisations-ID) und werden nur am Token-Endpunkt aus der
   Discovery erneuert. Lehnt der Server die Erneuerung ab, wurde das Gerät
   entfernt: Die lokalen Daten des Standorts werden gelöscht, und der
   Verbinden-Bildschirm öffnet sich mit vorbelegter Adresse (Host und
   Basispfad).
   Nennt die Discovery einen Hinweis der Hochschule (`instance.disclaimer`),
   zeigt die App ihn je Standort und Version einmal
   (`DisclaimerConfirmationStore`). Trägt die Token-Antwort der Kopplung
   `app_connect_disclaimer`, hat die Person diese Version schon in Stud.IP
   bestätigt, und die App übernimmt das beim Speichern der Verbindung.
3. **Daten.** Der JSON:API-Client lädt Veranstaltungen, Termine, Dateien,
   Ankündigungen, Nachrichten und Blubber; die Ergebnisse landen in Core Data und
   werden von dort angezeigt. Delta-Sync über `filter[updated_since]`.
4. **Hintergrund.** `BGTaskScheduler` aktualisiert die Daten; neue Inhalte werden
   über lokale Mitteilungen gemeldet. Das Widget liest die nächsten Termine aus
   der App Group.

---

## Externe Systeme

- **Stud.IP ab 6.0** (je Hochschule, von der Hochschule betrieben) – die
  Datenquelle. JSON:API über OAuth 2.0 + PKCE; kein Proxy, keine Replikation.
  Ressourcen, die ein Standort nicht anbietet, blendet die Oberfläche aus.
- **`app-connect`** (Stud.IP-Plugin am Standort) – Discovery, OAuth2-Client,
  Feature-Registry, Branding und Links. Die Feature-Registry entscheidet, was die
  App anzeigt; die Zugriffskontrolle bleibt bei den Stud.IP-Berechtigungen. Mit
  dem Feature `eventPlaces` (Version 1, Route `app-connect/course-dates/places`)
  fragt die App `GET /jsonapi.php/v1/app-connect/course-dates/places?filter[ids]=…`
  (bis zu 50 Termin-IDs) nach den Räumen eines Termins mit Koordinaten und Link
  zum Raumfinder; ohne das Feature oder wenn die Route scheitert, bleibt der
  Raum als Freitext.
- **OpenMensa** (optional) – Speisepläne, nur für Standorte, die eine Mensa
  hinterlegen.
- **Matomo des Standorts** (optional) – anonyme Nutzungsstatistik, nur wenn der
  Standort sie anbietet und die Person einwilligt. Solange die Discovery eines
  Standorts kein Matomo-Ziel liefert, nutzt die App einen Client, der nichts
  sendet, und blendet die Einwilligung aus.

Einen Server des Herausgebers gibt es nicht.

---

## Technische Bausteine

- Swift 5.9, durchgängig `async/await`; `actor` für gemeinsam genutzten,
  veränderlichen Zustand (z. B. den JSON:API-Client). `@Observable` (iOS 17).
  Pure SwiftUI; UIKit nur, wo ein Framework es verlangt (`QLPreviewController`,
  File-Provider-UI).
- **Auth:** AppAuth-iOS; Tokens liegen **ausschließlich in der Keychain**.
  Abmelden = Keychain leeren + lokale Daten löschen.
- **Persistenz:** Core Data und für einen angefangenen Chat eine geschützte Datei,
  rein lokal, vom Backup ausgenommen; Lightweight
  Migration zwischen Modellversionen.
- **Farbschemata:** `StudAppColorScheme` leitet alle Farb-Tokens (Akzent,
  zarte Töne, das Farbband, neun Veranstaltungstöne je Stud.IP-Farbgruppe) aus
  einem Schema ab; `ColorSchemeProvider` aktiviert die Wahl der Nutzer:innen,
  sonst das Schema des Standorts aus dem `branding`-Akzent der Discovery, sonst
  Aurora. Die Wahl ist eine App-Einstellung und überdauert das Abmelden; das
  Schema des Standorts endet mit der Sitzung.
- **Fähigkeitserkennung** über den Organisations-Datensatz, die Routenauskunft
  der JSON:API und die Rollenauflösung aus `/users/me` hält das Verhalten über
  Stud.IP-Versionen hinweg robust.

---

## Sicherheit und Datenschutz (kurz)

- OAuth 2.0 als öffentlicher Client mit PKCE – **kein Client-Secret im Binary**.
- Nur HTTPS, TLS 1.3 bevorzugt, mindestens TLS 1.2; keine personenbezogenen
  Daten in Logs oder URLs.
- Über Berechtigungen entscheidet der Server – die Oberfläche darf Aktionen
  ausblenden, maßgeblich ist die Antwort der JSON:API.
- Keine externen Tracker oder Werbe-SDKs; DSGVO-Export und „Alle lokalen Daten
  löschen“ sind eingebaut.

Siehe auch: [`README.md`](README.md) (Setup, Tests, Konventionen).

## English

Native iOS client for the Stud.IP learning platform (Swift 5.9, pure SwiftUI).
The app talks via **OAuth 2.0 (Authorization Code + PKCE, S256)** to the
**JSON:API** of the user's university. User data stays local in Core Data. There
is no central server: site-specific data comes from the Stud.IP plugin
**`app-connect`** running on the university's own Stud.IP.

![Architecture sketch iOS](assets/architektur-en.svg)

---

### Layers

The logical layering has **no cycles**; arrows mean "depends on":

1. **App / Feature** – entry and screens (`App/Features/<Name>/`). Thin views, no
   business logic.
2. **UI** – the single source for buttons, sheets, cards, empty/error/loading
   states, design tokens and theme. Feature code consumes, never re-implements.
3. **Domain (Core)** – entities, feature flags, role resolution, repository
   protocols, platform-neutral sync logic.
4. **Data** – JSON:API client, org directory, auth, persistence. Implements the
   repository protocols from the domain.
5. **Infrastructure** – the Apple frameworks (URLSession, Core Data, Keychain,
   BackgroundTasks, UserNotifications, WidgetKit, File Provider, Core Spotlight).

---

### Modules (SPM layout)

| Module | Responsibility | Platform |
|---|---|---|
| **App target** (`de.studapp.ios2`) | App entry, tab navigation, `App/Features/*`, composition root (`AppDependencies`) | iOS |
| **Extensions** | Widgets (`de.studapp.ios2.widgets`), File Provider (`de.studapp.ios2.fileprovider`); shared data via the app group `group.de.studapp2.open` | iOS |
| **StudIpUI** | Design tokens, theme, accessibility mode, all `StudApp*` components, empty/error/loading states | iOS; imports only `StudIpCore` |
| **StudIpCore** | Domain entities, JSON:API client and decoder, `OrgDirectoryClient`, feature flags, role resolution, repository protocols, platform-neutral sync logic | platform-neutral |
| **StudIpPlatform** | AuthService (AppAuth + Keychain), PersistenceController (Core Data), background sync and local notifications, File Provider support, Spotlight, OpenMensa, telemetry client | iOS; implements the protocols from `StudIpCore` |

#### Module rules

- Feature code **never** imports other feature code.
- `StudIpUI` imports **only** `StudIpCore` – no auth or persistence details.
- `StudIpCore` knows **no** persistence detail (Core Data lives in
  `StudIpPlatform`).

---

### Data flow

1. **Connecting.** The person scans the QR code of the "Stud.App connection"
   page in their Stud.IP profile, opens a connect link
   (`de.studapp2.open:/connect?host=…[&path=…]&p=…`) or types the address.
   When Stud.IP is installed below a path of its host
   (`https://example.org/studip/`), QR code and link carry that base path (rules
   in the contract [`contract/connect-link.md`](https://github.com/sys-cr/app-connect/blob/main/contract/connect-link.md) of `app-connect`, section 3), and
   every address the app builds starts with `<scheme>://<host><base path>`. The
   app fetches the `app-connect` Discovery
   `GET <base path>/jsonapi.php/v1/app-connect/discovery` (unauthenticated,
   public data only), validates it (`DiscoveryValidator`: payload version, one
   origin for every endpoint including the plugin's token endpoint, every
   endpoint below the base path, redirect URI, PKCE S256) and builds the
   organisation record from it; its id is host and base path
   (`example.org/studip`), for an instance at the root the host alone as
   before. Nothing connects before the person confirmed name and address. The record is kept in the session snapshot (`SessionOrgDirectoryClient`)
   and refreshed from the Discovery on every cold start. The app contains no
   site list; DEBUG builds can offer a local test instance.
2. **Sign-in.** Either the pairing code from the QR code is redeemed at the
   token endpoint of `app-connect` (`grant_type=urn:studip:app-connect:pairing`,
   no browser), or OAuth 2.0 Authorization Code with PKCE (S256) runs in the
   system browser sheet (AppAuth-iOS), followed by
   `POST /jsonapi.php/v1/app-connect/devices` so the device shows up in the
   person's device list. Redirect URI `de.studapp2.open:/oauth2/callback`.
   Tokens are stored in the Keychain (service = organisation ID) and refreshed
   only at the token endpoint from the Discovery. A refresh the server rejects
   means the device was removed: the site's local data is deleted and the
   connect screen opens with the address (host and base path) filled in.
   If the Discovery names a notice of the university (`instance.disclaimer`),
   the app shows it once per site and version (`DisclaimerConfirmationStore`).
   When the token answer of the pairing carries `app_connect_disclaimer`, the
   person already confirmed that version in Stud.IP, and the app takes this
   over as it saves the connection.
3. **Data.** The JSON:API client fetches courses, events, files,
   announcements, messages and Blubber; results are stored in Core Data and
   shown from there. Delta sync via `filter[updated_since]`.
4. **Background.** `BGTaskScheduler` refreshes data; new content is announced
   with local notifications. The widget reads the next events from the app
   group.

---

### External systems

- **Stud.IP 6.0 or later** (per university, operated by the university) – the
  data source. JSON:API over OAuth 2.0 + PKCE; no proxy, no replication.
  Resources a site does not offer are hidden in the UI.
- **`app-connect`** (Stud.IP plugin at the site) – Discovery, OAuth2 client,
  feature registry, branding and links. The feature registry decides what the
  app shows; access control stays with Stud.IP permissions. With the feature
  `eventPlaces` (version 1, route `app-connect/course-dates/places`) the app
  asks `GET /jsonapi.php/v1/app-connect/course-dates/places?filter[ids]=…`
  (up to 50 date ids) for the rooms of a session with coordinates and a room
  finder link; without it, or when the route fails, the free-text room stays.
- **OpenMensa** (optional) – canteen menus, only for sites that configure one.
- **Matomo of the site** (optional) – anonymous usage statistics, only if the
  site offers them and the user opts in. Until a site's Discovery provides a
  Matomo target, the app uses a client that sends nothing and hides the opt-in.

There is no server operated by the publisher.

---

### Technical building blocks

- Swift 5.9, `async/await` throughout; `actor` for shared mutable state (e.g. the
  JSON:API client). `@Observable` (iOS 17). Pure SwiftUI; UIKit only where a
  framework requires it (`QLPreviewController`, File Provider UI).
- **Auth:** AppAuth-iOS; tokens live **exclusively in the Keychain**. Logout =
  Keychain clear + local data clear.
- **Persistence:** Core Data, and a protected file for an unfinished chat,
  purely local, excluded from backups; lightweight
  migration between model versions.
- **Colour schemes:** `StudAppColorScheme` derives every colour token (accent,
  soft tints, the band, nine course tones by Stud.IP colour group) from one
  scheme; `ColorSchemeProvider` activates the user's choice, else the site's
  scheme from the Discovery `branding` accent, else Aurora. The choice is an app
  setting and survives sign-out; the site's scheme is dropped with the session.
- **Capability detection** via the organisation record, the JSON:API route
  information and role resolution from `/users/me` keeps behaviour graceful
  across Stud.IP versions.

---

### Security and privacy (short)

- OAuth 2.0 as a public client with PKCE – **no client secret in the binary**.
- HTTPS only, TLS 1.3 preferred, TLS 1.2 minimum; no personal data in logs or
  URLs.
- The server decides on permissions – the UI may hide actions, the JSON:API
  response is authoritative.
- No external trackers or advertising SDKs; GDPR export and "Delete all local
  data" are built in.

See also: [`README.md`](README.md) (setup, tests, conventions).
