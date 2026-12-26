# Termine, Stundenplan und Ablaufplan

**Deutsch** · [English](#english)

> Anwender-Doku – iOS-App.

---

## Stundenplan-Tab

Im Tab **Termine** siehst du deinen vollständigen Stundenplan als chronologische Timeline:

- Pro Tag eine Sektion mit Datum (Sticky-Header beim Scrollen).
- **Heute** ist visuell hervorgehoben – fett, Akzentfarbe, Punkt-Icon (drei Status-Kanäle für Barrierefreiheit).
- Termine erscheinen als Karten mit Uhrzeit, Titel, Ort und der Veranstaltungs-Farbe als 8-pt-Streifen links.
- Ein **„Live"-Pill** signalisiert aktuell laufende Termine.
- Tipp auf eine Karte öffnet die Termin-Detailansicht.

Standardmäßig öffnet sich die Liste mit dem nächsten anstehenden Termin oben. Vergangene Termine zeigt der **„Vergangene anzeigen"-Button** ganz unten.

## Stundenplan

Über den Umschalter oben wechselst du von der Liste zum **Stundenplan**. Er ist eine Wochenvorlage von Montag bis Freitag – ohne konkrete Daten:

- Er zeigt alle **wöchentlich wiederkehrenden Veranstaltungstermine** und deine **eigenen Einträge** aus Stud.IP, jeweils an ihrem Wochentag und zu ihrer Uhrzeit.
- Oben wählst du das **Semester**; voreingestellt ist das aktuelle. Beim Wechsel lädt die App den Stundenplan des gewählten Semesters.
- Termine, die nur alle zwei (oder mehr) Wochen stattfinden, tragen einen Hinweis wie **„14-täglich"**.
- Der heutige Wochentag ist in der Kopfzeile hervorgehoben.
- Tipp auf einen Veranstaltungstermin öffnet den nächsten Termin dieser Veranstaltung (oder die Veranstaltung selbst). Einzeltermine und Ausfälle siehst du in der Liste.
- Über das Aktionsmenü exportierst du den Stundenplan als **PDF** oder druckst ihn – mit dem Semester im Titel.

## Termin-Detail

Pro Termin:

- Datum, Uhrzeit, Dauer
- Veranstaltung (Tipp wechselt zum Kurs-Detail)
- Ort – kennt deine Hochschule die Lage des Raums, ist er unterstrichen: ein Tipp bietet „In Karten öffnen“ und/oder „Standortfinder öffnen“
- Beschreibung / Sitzungs-Thema (falls hinterlegt)

## Ausfälle

Termine, die in Stud.IP als ausgefallen eingetragen sind, stehen weiter in den Listen, aber mit
**Fällt aus** (Symbol und Wort). Sie zählen nie als „Als Nächstes“ und erscheinen nicht im Widget.

## Erinnerungen

Unter **Einstellungen → Mitteilungen & Aktualisierung → Termine** kann Stud.App dich vor jedem
Termin deiner Veranstaltungen erinnern – 10 Minuten, 30 Minuten oder 1 Stunde vorher. Die Mitteilung
nennt Veranstaltung, Beginn und Raum. Geplant wird für die nächsten zwei Wochen; die Planung erneuert
sich, sobald du die App öffnest oder die Termine aktualisiert werden. Ausgefallene Termine bekommen
keine Erinnerung. Beim Abmelden werden alle geplanten Erinnerungen gelöscht.

## Ablaufplan pro Veranstaltung

Öffnest du eine Veranstaltung im Tab **Veranstaltungen**, steht die **nächste Sitzung** direkt unter dem Kopf; der Block **Ablaufplan** darunter zeigt die Sitzungen danach. Tipp auf den Block öffnet den **vollen Ablaufplan**: jede Sitzung der Veranstaltung mit Datum, Uhrzeit, Thema und Ort, mit demselben Layout wie die globale Terminliste.

## Kalender-Abonnement

Im **Aktionsmenü** der Termine (oben rechts) findest du **„Kalender abonnieren …“**. Das schreibt deinen Stundenplan als iCal-Feed in deine iOS-Kalender-App – Änderungen in Stud.IP kommen automatisch an.

Bietet deine Hochschule das über das `app-connect`-Plugin an, genügt eine Aktion: Die App holt deinen persönlichen Schlüssel ab und übergibt den Kalender an iOS. Sonst führt der Weg über die Veröffentlichungsseite in Stud.IP: Dort kopierst du den Schlüssel und fügst ihn in der App ein.

Das Abo läuft auch weiter, wenn du dich in der App abmeldest – das Abmelden löscht nur den Schlüssel in der App. Beenden kannst du es in der Kalender-App. Damit der alte Schlüssel nicht weitergilt, setzt du ihn in der App zurück (**„Schlüssel zurücksetzen"** im selben Blatt).

## Datenschutz

- Termine werden aus Stud.IP lokal gespiegelt.
- „In Karten öffnen“ gibt Raumname und Koordinaten erst in dem Moment an Apple Karten weiter, in dem du darauf tippst.
- Beim Kalender-Abonnement bleibt der Schlüssel zum Feed auf deinem Gerät; gibst du den Feed an Dritte weiter, sind deine Termine dort lesbar – Apple Kalender kommuniziert dann direkt mit Stud.IP, nicht über die App.

## English

> User documentation – iOS app.

---

### Schedule tab

The **Schedule tab** shows your full weekly timeline as a chronological list:

- One section per day with a sticky date header.
- **Today** is visually highlighted – bold, accent color, dot icon (three accessibility channels).
- Each event is a card with start/end time, title, location and the course-specific colour as an 8-pt stripe on the left.
- A **"Live" pill** marks events that are currently running.
- Tap a card to open the event detail.

The list opens with the next upcoming event at the top. Past events appear when you tap the **"Show past events"** button at the bottom.

### Timetable

Use the switch at the top to go from the list to the **timetable**. It is a Monday-to-Friday template without concrete dates:

- It shows all **weekly recurring course dates** and your **personal entries** from Stud.IP, each on its weekday and at its time.
- Pick the **semester** at the top; the current one is preselected. Switching loads that semester's timetable.
- Dates that only take place every two (or more) weeks carry a hint such as **"Every other week"**.
- Today's weekday is highlighted in the header row.
- Tap a course date to open its next session (or the course). Single dates and cancellations are in the list.
- The action menu exports the timetable as a **PDF** or prints it – with the semester in the title.

### Event detail

Per event:

- Date, time, duration
- Course (tap to jump to course detail)
- Location – if your university knows where the room is, it is underlined: tapping it offers "Open in Maps" and/or "Open room finder"
- Description / session topic (if the lecturer set one)

### Cancelled sessions

Sessions marked as cancelled in Stud.IP stay in the lists, marked **Cancelled** (icon and word).
They never count as “Next up” and do not appear in the widget.

### Reminders

Under **Settings → Notifications & refresh → Sessions**, Stud.App can remind you before each session
of your courses – 10 minutes, 30 minutes or 1 hour before. The notification names the course, the
start and the room. Reminders are planned for the next two weeks and renewed whenever you open the
app or the sessions are refreshed. Cancelled sessions get no reminder. Signing out deletes all
planned reminders.

### Per-course schedule plan

When you open a course from the **Courses tab**, the **next session** sits right below the head; the **Schedule plan** block below shows the sessions after it. Tap the block to open the **full schedule plan**: every session of the course with date, time, topic and location, using the same layout as the global schedule.

### Calendar subscription

In the **schedule action menu** (top right) you'll find **"Subscribe to calendar …"**. It writes your schedule as an iCal feed into iOS Calendar – changes in Stud.IP arrive automatically.

Where your university offers this through the `app-connect` plugin, one action is enough: the app fetches your personal key and hands the calendar to iOS. Otherwise the way leads through the publishing page in Stud.IP: copy the key there and paste it in the app.

The subscription also keeps running when you sign out of the app – signing out only deletes the key in the app. You end it in the Calendar app. So that the old key stops working, reset it in the app (**"Reset the key"** in the same sheet).

### Privacy

- Events mirror locally from Stud.IP.
- "Open in Maps" hands the room name and coordinates to Apple Maps only at the moment you tap it.
- For the calendar subscription, the feed key stays on your device; if you share the feed elsewhere, your events become readable there – Apple Calendar then talks to Stud.IP directly, not through the app.
