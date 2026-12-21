# Ankündigungen

**Deutsch** · [English](#english)

> Anwender-Doku – iOS-App.

---

## Ankündigungen-Tab

Im Tab **Ankündigungen** siehst du eine chronologische Liste aller News aus deinen Veranstaltungen und der Hochschul-Allgemein-Ankündigungen.

- **Ungelesene** werden mit einer Punkt-Markierung versehen.
- Die Liste startet mit dem Filter **„Ungelesen"** – alle gelesenen Einträge sind ausgeblendet. Über das Aktionsmenü oben rechts kannst du auf „Alle" wechseln.
- **Pull-to-Refresh** zieht den Server-Stand neu.

## Eintrag öffnen

Tipp auf einen Eintrag öffnet die Detail-Ansicht mit Titel, Veranstaltung, Autor, Datum, „Gültig bis …" (falls gesetzt) und dem vollen Text. HTML-formatierte Stud.IP-Ankündigungen werden sicher gerendert (keine Skripte, keine Tracker).

## Massen-Aktionen

Über das Aktionsmenü oben rechts:

- **„Alle als gelesen markieren"** – markiert alles, was aktuell sichtbar ist (also den gefilterten Filter respektierend).
- **„Auswählen…"** – startet den Auswahl-Modus mit Checkboxen pro Zeile. Per Swipe nach links kannst du auch einzelne Einträge als gelesen markieren.

Beim Massen-Markieren mit ≥ 20 Einträgen kommt eine Bestätigungs-Abfrage; ab ≥ 10 Einträgen siehst du einen Fortschritts-Balken am unteren Rand.

## Auf einer Veranstaltungs-Seite

Öffnest du eine Veranstaltung, siehst du im Kurs-Detail die Karte **„Ankündigungen"** mit den drei jüngsten News dieses Kurses. Tipp führt vorerst auf den globalen Ankündigungen-Tab – eine direkte Detail-Route folgt mit 2.1.

## Datenschutz

- Lese-Status für Ankündigungen wird **lokal** geführt (Stud.IP exponiert dafür aktuell keinen Server-Schalter).
- Ankündigungs-Inhalte werden lokal gespiegelt und beim Logout gelöscht.

## English

> User documentation – iOS app.

---

### Announcements tab

The **Announcements tab** lists every news entry from your courses and the university-wide announcements, in chronological order.

- **Unread** entries carry a dot marker.
- The list opens with the **"Unread"** filter – read entries are hidden. Use the action menu (top right) to switch to "All".
- **Pull-to-refresh** pulls a fresh server state.

### Opening an entry

Tap an entry to open the detail view with title, course, author, date, "Valid until …" (if set) and the full body. HTML-formatted Stud.IP announcements are rendered safely (no scripts, no trackers).

### Bulk actions

From the action menu (top right):

- **"Mark all as read"** – marks everything currently visible (respecting the active filter).
- **"Select…"** – enters select mode with per-row checkboxes. You can also swipe left on a single row to mark it read.

Marking ≥ 20 items shows a confirmation dialog; ≥ 10 items show a progress overlay at the bottom.

### On a course page

When you open a course, the course detail surfaces an **Announcements** card with the three most recent news entries for that course. Tap leads back to the global Announcements tab for now – a direct detail route lands with 2.1.

### Privacy

- Read status for announcements lives **locally** (Stud.IP does not expose a server-side flag for this today).
- Announcement bodies are mirrored locally and wiped at logout.
