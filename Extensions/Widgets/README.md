# Widget-Erweiterung · Widget extension

**Deutsch** · [English](#english)

WidgetKit-Erweiterung `de.studapp.ios2.widgets`. Das Target `StudAppWidgets`
baut die Quellen in diesem Ordner und bettet sie als
`PlugIns/StudAppWidgets.appex` in die App ein.

## Aufbau

```
Extensions/Widgets/
├── README.md
├── PrivacyInfo.xcprivacy          Datenschutz-Manifest (für die Einreichung nötig)
├── Localizable.xcstrings          Texte der Widgets (de + en)
├── Bundle/
│   ├── StudAppWidgetBundle.swift  @main-Einstieg, listet alle Widgets
│   └── WidgetSharedStore.swift    Lese-Adapter für die App-Gruppe
├── NextEvent/
│   ├── NextEventEntry.swift       Timeline-Eintrag
│   ├── NextEventProvider.swift    TimelineProvider, Aktualisierung alle 30 Minuten
│   ├── NextEventWidget.swift      Widget-Konfiguration
│   ├── NextEventWidgetViews.swift Ansichten für small und medium
│   ├── NextEventLargeView.swift   Ansicht für large
│   └── NextEventAccessoryViews.swift  Familien für den Sperrbildschirm
└── Privacy/
    └── WidgetPrivacy.swift        Hilfen für eine Anzeige ohne personenbezogene Daten
```

Konfiguration des Targets: `Config/Widgets/Info.plist` (die `CFBundle*`-Schlüssel
sind dort nötig, weil das Target mit `GENERATE_INFOPLIST_FILE = NO` baut) und
`Config/Widgets/StudAppWidgets.entitlements` (App-Gruppe
`group.de.studapp2.open`, gemeinsam mit der Haupt-App und dem File Provider).
Paket-Abhängigkeit: `StudIpUI`.

## Bereitstellung der App-Gruppe

Für Signieren und Ausführen auf einem Gerät muss die App-Gruppe
`group.de.studapp2.open` im Apple-Developer-Portal für **beide** Bundle-IDs
(`de.studapp.ios2` und `de.studapp.ios2.widgets`) im eigenen
Entwicklungsteam eingerichtet sein; ein eigenes Team trägt dafür eigene Kennungen ein (siehe Entwicklerhandbuch). Mit
automatischer Signierung ergänzt Xcode sie, sobald die Gruppe existiert. Ohne
sie baut das Target trotzdem, der gemeinsame Speicher bleibt aber leer.

## Datenweg

Nach jeder Synchronisierung des Stundenplans schreibt die Haupt-App
(`App/Shell/WidgetAppGroupWriter.swift`) in
`UserDefaults(suiteName: "group.de.studapp2.open")`:

| Schlüssel | Inhalt |
|---|---|
| `widget.next_events` | JSON-Array mit bis zu 12 Terminen der nächsten 7 Tage (Datumsangaben nach ISO 8601) |
| `widget.last_write_at` | Beginn der letzten erfolgreichen Synchronisierung; nach einer fehlgeschlagenen bleibt der bisherige Wert stehen |

Das Widget liest nur. Keine Serveranfrage, kein Netzwerkzugriff. Liegt die
letzte erfolgreiche Synchronisierung mehr als 24 Stunden zurück, zeigt das
Widget statt veralteter Termine einen Hinweis zum Aktualisieren. Abmelden und das Löschen der lokalen
Daten leeren beide Schlüssel.

## Was angezeigt wird

| Familie | Inhalt |
|---|---|
| small | Nächster Termin: Veranstaltung, Uhrzeit, Raum |
| medium | Zusätzlich bis zu 2 weitere Termine |
| large | Nächster Termin plus bis zu 4 weitere Termine |
| accessoryInline / accessoryCircular | Sperrbildschirm: Veranstaltung und Uhrzeit oder die Zeit bis zum Beginn (in der letzten Stunde als Countdown, ab einem Tag Abstand als Wochentag) |
| accessoryRectangular | Sperrbildschirm: Veranstaltung, Uhrzeit und Raum |

Ein Tippen auf ein Widget öffnet die App.

## Datenschutz

- Keine Namen von Lehrenden, keine Beschreibungen, keine Dateiinhalte – nur
  Veranstaltung, Uhrzeit und Raum.
- Keine Kennungen verlassen die Sandbox der App.
- Der Sperrbildschirm ist öffentlich sichtbar, deshalb zeigt er so wenig wie
  möglich. In allen Widget-Größen, auch auf dem Home-Bildschirm, sind
  Veranstaltung und Raum mit `.privacySensitive()` als vertraulich markiert.
  Ob und wann iOS solche Angaben verdeckt, entscheidet das System.

## English

WidgetKit extension `de.studapp.ios2.widgets`. The `StudAppWidgets` target
builds the sources in this folder and embeds them in the app as
`PlugIns/StudAppWidgets.appex`.

### Layout

```
Extensions/Widgets/
├── README.md
├── PrivacyInfo.xcprivacy          Privacy manifest (required for submission)
├── Localizable.xcstrings          Widget strings (de + en)
├── Bundle/
│   ├── StudAppWidgetBundle.swift  @main entry, lists all widgets
│   └── WidgetSharedStore.swift    Read adapter for the app group
├── NextEvent/
│   ├── NextEventEntry.swift       Timeline entry
│   ├── NextEventProvider.swift    TimelineProvider, 30-minute refresh
│   ├── NextEventWidget.swift      Widget configuration
│   ├── NextEventWidgetViews.swift Views for small and medium
│   ├── NextEventLargeView.swift   View for large
│   └── NextEventAccessoryViews.swift  Lock Screen families
└── Privacy/
    └── WidgetPrivacy.swift        Helpers for PII-free display
```

Target configuration: `Config/Widgets/Info.plist` (the `CFBundle*` keys are
required there because the target builds with `GENERATE_INFOPLIST_FILE = NO`)
and `Config/Widgets/StudAppWidgets.entitlements` (app group
`group.de.studapp2.open`, shared with the main app and the File Provider).
Package dependency: `StudIpUI`.

### App group provisioning

Signing and running on a device requires the app group
`group.de.studapp2.open` to be provisioned in the Apple Developer portal for
**both** bundle IDs (`de.studapp.ios2` and `de.studapp.ios2.widgets`) under
your own development team; another team sets identifiers of its own (see the developer guide). With
automatic signing Xcode adds it once the group exists. Without it the target
still builds, but the shared storage stays empty.

### Data path

After every schedule sync the main app (`App/Shell/WidgetAppGroupWriter.swift`)
writes into `UserDefaults(suiteName: "group.de.studapp2.open")`:

| Key | Content |
|---|---|
| `widget.next_events` | JSON array of up to 12 events of the next 7 days (ISO 8601 dates) |
| `widget.last_write_at` | Start of the last successful sync; a failed sync leaves the previous value |

The widget only reads. No server round trip, no network access. If the last
successful sync is more than 24 hours old, the widget shows a refresh hint
instead of outdated events. Sign-out and the local-data wipe clear both keys.

### What is shown

| Family | Content |
|---|---|
| small | Next event: course, time, room |
| medium | Additionally up to 2 further events |
| large | Next event plus up to 4 further events |
| accessoryInline / accessoryCircular | Lock Screen: course and time, or the time left until the start (within the last hour as a countdown, a day or more ahead as the weekday) |
| accessoryRectangular | Lock Screen: course, time and room |

Tapping a widget opens the app.

### Privacy

- No lecturer names, no descriptions, no file contents: only course, time
  and room.
- No identifiers leave the app sandbox.
- The Lock Screen is publicly visible, so it shows as little as possible. In
  every widget family, the Home Screen ones included, course and room are
  marked `.privacySensitive()`. Whether and when iOS hides such content is up
  to the system.
