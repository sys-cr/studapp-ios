# Änderungen

**Deutsch** · [English](#english)

Alle nennenswerten Änderungen stehen in dieser Datei. Das Format folgt
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), die Versionierung
[Semantic Versioning](https://semver.org/).

<a id="v1.1.0"></a>

## [1.1.0] – 2026-12-22

Zum Ausprobieren: [Testfälle zu 1.1.0](TESTCASES.md#v1.1.0)

### Hinzugefügt

- <a id="zu-ios-006-1"></a>Courseware erscheint so, wie die Lehrenden sie gestaltet haben. Texte
  behalten Tabellen, Abbildungen und Bildgrößen, und Bilder stehen an ihrer
  Stelle, auch neben Text. Im dunklen Modus passen sich die Farben an, damit
  alles lesbar bleibt. Blickfang, Merksatz, Zeitstrahl und Schreibmaschine
  zeigen ihre Farben, Symbole und Schriften. Diagramme, Galerien, Lernkarten,
  Vorher-Nachher-Vergleiche und Bildkarten öffnen sich direkt in der App.
  Halbbreite Abschnitte stehen auf dem iPad nebeneinander. Formeln sind
  gesetzt, auch ohne Netz; LTI-Inhalte und Zeichnungen auf einer Zeichenfläche öffnen
  sich weiter im Browser.
  Test: [IOS-006](TESTCASES.md#ios-006).
- <a id="zu-ios-013-1"></a>Die App läuft auf dem iPad in voller Größe: Eine Seitenleiste mit den fünf
  Bereichen ersetzt dort die Tableiste, lange Texte und Formulare bleiben auf
  eine lesbare Breite begrenzt, und die Einstellungen öffnen sich als Fenster in
  der Mitte. Die Seitenleiste lässt sich einklappen und über den Knopf oben links
  wieder öffnen. In einem schmalen Fenster erscheint die Tableiste. Was du gerade
  schreibst oder geöffnet hast, bleibt beim Wechsel erhalten.
  Test: [IOS-013](TESTCASES.md#ios-013).
- <a id="zu-ios-002-1"></a>Ein Stud.IP, das unter einem Pfad seines Hosts liegt (etwa
  `https://example.org/studip/`), lässt sich verbinden: Die App liest den
  Basispfad aus QR-Code, Connect-Link (`path`) und eingegebener Adresse
  (`example.org/studip`, auch aus einer kopierten Browser-Adresse wie
  `https://example.org/studip/dispatch.php/start`), fragt die Discovery unter
  diesem Pfad ab und erkennt die Instanz an Host und Basispfad. Bestehende Verbindungen an der
  Wurzel eines Hosts behalten ihre Kennung (sys-cr/app-connect#6).
  Test: [IOS-002](TESTCASES.md#ios-002).
- Ist dein Konto für die App gesperrt oder lässt die Hochschule Konten mit
  Admin- oder Root-Rolle nicht zu, sagt die App das nach dem Abmelden und
  schon beim Verbinden und nennt Stud.IP im Browser als Weg, der offen bleibt.
  Bisher erschien nur ein Verbindungsfehler (sys-cr/app-connect#61).
- Hat die Hochschule einen Hinweis hinterlegt, etwa dass die App kein Angebot
  der Hochschule ist, zeigt die App ihn nach dem Verbinden einmal an und lässt
  ihn bestätigen. Hast du ihn schon in Stud.IP beim Erzeugen des QR-Codes
  bestätigt, fragt die App nicht noch einmal. Er erscheint erst wieder, wenn
  die Hochschule den Text ändert oder du alle lokalen Daten löschst
  (sys-cr/app-connect#66).
- <a id="zu-ios-020-1"></a>Schlägt eine Anfrage wegen eines Fehlers im Stud.IP oder in der App
  endgültig fehl, zeigt die App HTTP-Status, Fehlercode und Referenz. Du kannst
  die Angaben kopieren oder, wenn deine Hochschule eine Support-Adresse
  hinterlegt hat, gleich eine Mail an den Support öffnen. Derselbe Fehler
  meldet sich höchstens alle 15 Minuten, Wartungspausen gar nicht. Damit der
  Support den Fehler zuordnen kann, sendet die App bei ihren Anfragen an die
  Schnittstelle deines Stud.IP (Daten, Verbindung, Anmeldung und Downloads,
  auch aus der Dateien-App) ihre Versionsnummer mit, keine Angaben zu dir oder
  deinem Gerät (sys-cr/app-connect#65).
  Test: [IOS-020](TESTCASES.md#ios-020).
- <a id="zu-ios-005-1"></a>Das Forum einer Veranstaltung öffnet in der App, ab Stud.IP 6.1 und soweit
  das Stud.IP es für die App freigibt: Diskussionen durchsuchen, sortieren und
  auf ungelesene eingrenzen, Beiträge lesen, antworten, zitieren und mit Emojis
  reagieren. Geschlossene und angeheftete Diskussionen sind gekennzeichnet.
  Gibt das Stud.IP das Forum nicht frei oder ist es älter, führt die App zum
  Forum im Web.
  Test: [IOS-005](TESTCASES.md#ios-005).
- <a id="zu-ios-005-2"></a>Die Kachel „Forum“ über der Veranstaltungsliste zeigt die Diskussionen aller
  aktuellen Veranstaltungen in einer Liste, die neuesten zuerst. Sie lässt sich
  auf Diskussionen eingrenzen, in denen du geschrieben oder die du in Stud.IP
  abonniert hast.
  Test: [IOS-005](TESTCASES.md#ios-005).
- <a id="zu-ios-005-3"></a>Forum, Forum-Kacheln und Forum-Widget erscheinen nur, wenn die Hochschule das Forum in
  app-connect eingeschaltet hat (`APP_CONNECT_FEATURE_FORUM`, ab app-connect
  1.3.1, ab Werk aus).
  Tests: [IOS-005](TESTCASES.md#ios-005), [IOS-023](TESTCASES.md#ios-023).
- <a id="zu-ios-005-4"></a>Das Widget „Neues im Forum“ für „Aktuelles“ zeigt die drei Diskussionen mit
  den neuesten Beiträgen und markiert ungelesene. Es führt direkt in die
  Diskussion oder zu den Foren aller Veranstaltungen. Du schaltest es über
  „Widget hinzufügen“ ein.
  Test: [IOS-005](TESTCASES.md#ios-005).
- <a id="zu-ios-005-5"></a>Wer anonym geschrieben hat, bleibt auch in Zitaten anonym. Personen lassen
  sich im Forum ausblenden wie in Blubber und bei Nachrichten, Beiträge melden.
  Test: [IOS-005](TESTCASES.md#ios-005).
- Die Datenauskunft und der Datenschutztext der App nennen die Forumsbeiträge,
  die auf dem Gerät gespeichert sind. Die Datenauskunft enthält auch noch nicht
  gesendete Chat-Nachrichten und einen angefangenen Chat.
- Die Veranstaltungsliste und das Widget „Aktuelle Veranstaltung“ auf der Startseite
  zeigen das Bild, das eine Veranstaltung in Stud.IP hat. Ohne eigenes Bild
  stehen dort wie bisher die Initialen auf der Kursfarbe.
- <a id="zu-ios-021-1"></a>Echtheitsnachweis der App: Verlangt eine Hochschule den App-Nachweis von
  app-connect, weist die App beim Verbinden per QR-Code und im Browser mit App
  Attest nach, dass sie die Stud.App aus dem App Store ist, und unterschreibt
  jede Erneuerung ihres Zugangs mit diesem Schlüssel. Bei der Anmeldung im
  Browser nennt die App ihr Gerät gleich beim Code-Tausch. Hochschulen ohne den
  Nachweis merken davon nichts, und die App spricht für sie nicht mit Apple.
  Lehnt eine Hochschule die App ab, sagt die App, ob sie aktualisiert werden
  muss oder sich nicht ausweisen kann. Hinweis „Schutz vor nachgebauten Apps“
  in der Anleitung und Absatz in der Datenschutzerklärung.
  Test: [IOS-021](TESTCASES.md#ios-021).

### Geändert

- <a id="zu-ios-012-1"></a>Die Einstellungen beginnen mit den Seiten für Erscheinungsbild, Mitteilungen,
  Privatsphäre und Sprache; der Schnellzugriff folgt darunter. Er zeigt zuerst
  die Kacheln deiner Hochschule, etwa Campus-Management, Bibliothek und Support,
  dann Hilfe, Support und die neue Kachel zur Website von Stud.App.
  Test: [IOS-012](TESTCASES.md#ios-012).
- Die Profilkarte in den Einstellungen zeigt dein Profilbild aus Stud.IP statt
  deiner Initialen. Ohne eigenes Bild erscheint der Standard-Avatar von Stud.IP.
- Der Abgleich der Ankündigungen prüft mit einer einzigen Anfrage, ob das
  Stud.IP nur Änderungen liefern kann, statt mit einer je Veranstaltung. Das
  spart dem Server viele abgelehnte Anfragen.
- <a id="zu-ios-012-2"></a>Der Link zur Website unter „Über“ teilt der Seite mit, dass der Aufruf aus
  der App kommt, und bei englischer App-Sprache auch die Sprache. Die Website
  zeigt dann einen freiwilligen Spendenaufruf. Angaben zu dir oder deinem
  Gerät enthält der Link nicht.
  Test: [IOS-012](TESTCASES.md#ios-012).
- Der Name eines Blubber-Kanals steht im Kopf genau so, wie er geschrieben ist.
  Bisher konnten Zeichen darin als Formatierung oder Link gedeutet werden.
- <a id="zu-ios-007-2"></a>Nachrichten zeigen, von wem sie sind: Im Posteingang steht der Name unter dem
  Betreff, in der Nachricht selbst über der Uhrzeit. Bei deinen eigenen
  Nachrichten entfällt er, und die Suche findet Nachrichten auch nach dem
  Absender.
  Test: [IOS-007](TESTCASES.md#ios-007).
- <a id="zu-ios-007-3"></a>Die Suche in den Veranstaltungen findet auch die Veranstaltungsnummer und die
  Lehrenden. Deren Namen fragt die App erst beim Suchen ab und speichert sie
  nicht auf dem Gerät.
  Test: [IOS-007](TESTCASES.md#ios-007).

### Behoben

- <a id="zu-ios-015-1"></a>Einstellungen: Nimmst du Stud.App die Erlaubnis für Mitteilungen in den
  iOS-Einstellungen, stehen die Schalter in der App auf „aus“ und sagen, warum.
  Bisher zeigten sie weiter „an“, obwohl nichts mehr ankam. Erlaubst du
  Mitteilungen wieder, gilt deine frühere Wahl.
  Test: [IOS-015](TESTCASES.md#ios-015).
- Das Abmelden bleibt nicht mehr stehen, wenn die Mitteilungszentrale des
  iPhones nicht antwortet.
- Das Abbrechen der Anmeldung im Browser kann die App nicht mehr abstürzen
  lassen (AppAuth 3.1).
- Hast du in den iOS-Einstellungen Englisch für die App gewählt und nutzt auch
  Stud.IP auf Englisch, bleibt diese Wahl erhalten, wenn du „Sprache folgt
  Stud.IP“ ausschaltest.
- <a id="zu-ios-014-1"></a>Bei sehr großer Schrift bleiben Texte lesbar: Wörter brechen nicht mehr
  mitten im Wort um, Titel, Hinweise und Semesterauswahl werden nicht mehr
  abgeschnitten, und in den Listen der Veranstaltungen und Dateien steht der
  Text in voller Breite unter dem Symbol.
  Test: [IOS-014](TESTCASES.md#ios-014).
- <a id="zu-ios-014-2"></a>In der Terminliste und im Ablaufplan brechen Uhrzeiten nicht mehr um, weder
  mit „AM“ und „PM“ noch bei sehr großer Schrift. Dort steht die Zeit über dem
  Titel.
  Test: [IOS-014](TESTCASES.md#ios-014).
- Die nächsten Sitzungen auf der Startseite, die Zurück-Knöpfe und das Menü im
  Blubber-Chat lassen sich leichter treffen. VoiceOver liest jede Sitzung als
  ein Element vor.
- <a id="zu-ios-001-1"></a>Nach dem Anmelden erscheint die App sofort in den Farben der Hochschule,
  nicht erst nach dem nächsten Start.
  Test: [IOS-001](TESTCASES.md#ios-001).
- <a id="zu-ios-001-2"></a>Nach dem Anmelden füllt sich die Kachel „Neueste Dateien“ auf der Startseite
  von selbst, nicht erst nach dem Öffnen des Dateibereichs. Bis dahin steht
  dort, dass die Dateien geladen werden.
  Test: [IOS-001](TESTCASES.md#ios-001).
- Nach dem Anmelden erscheint die Kachel „Aktuelle Veranstaltung“ auf der
  Startseite, sobald die Veranstaltungen geladen sind, nicht erst nach einem
  Wechsel des Bereichs.
- Der Stundenplan lädt gleich nach dem Anmelden, nicht erst beim Öffnen.
- Das Widget mit dem nächsten Termin stürzt nicht mehr ab, wenn mehrere
  Termine anstehen. Es nennt den Tag, wenn der Termin nicht heute ist. Auf dem
  Sperrbildschirm läuft in der letzten Stunde vor Beginn ein Countdown.
- <a id="zu-ios-008-1"></a>Ging nur die Antwort des Servers verloren, sendet die App eine
  Blubber-Nachricht nicht noch einmal, auch nicht nach einem Neustart oder
  bei falsch gehender Uhr. Auch ein neuer Chat und seine erste Nachricht
  entstehen nicht doppelt: Ein angefangener Chat steht wieder im Formular und
  lässt sich fortsetzen oder verwerfen, auch wenn du es geschlossen oder die
  App beendet hast. Sein Text steht fest, sobald Stud.IP ihn haben kann.
  Läuft der letzte Versuch noch, wartet das Formular auf ihn; vor dem
  Verwerfen sagt die App, dass ein schon angelegter Chat in Stud.IP bleibt.
  Entfernst du die Chat-Kachel, verschwindet auch er. Zwei Nachrichten mit demselben Text kommen beide
  an.
  Test: [IOS-008](TESTCASES.md#ios-008).
- Kann das Gerät den Echtheitsnachweis einen Tag lang nicht erstellen, fragt
  die App die Hochschule ohne ihn. Verlangt sie den Nachweis, sagt die App, dass
  du dich neu verbinden musst, statt dauerhaft offline zu wirken.
- Überschneiden sich zwei Verbindungsversuche, gehört der gespeicherte
  Echtheitsnachweis immer zur gespeicherten Anmeldung. Auch eine abgebrochene
  Anmeldung hinterlässt weder die Geräte-ID noch den Schlüssel des Nachweises.
- <a id="zu-ios-003-1"></a>Nach dem Abmelden schreibt eine noch laufende Anfrage keine Daten des
  vorigen Kontos mehr auf das Gerät, auch nicht Profil, Ordner oder den
  Kalenderschlüssel. Jeder Weg aus der App meldet das Gerät
  auch beim Server ab, ebenso eine abgebrochene oder ersetzte Anmeldung,
  auch wenn du die App mittendrin beendet oder dich gleich danach bei einer
  anderen Hochschule angemeldet hast.
  Tests: [IOS-003](TESTCASES.md#ios-003), [IOS-022](TESTCASES.md#ios-022).
- <a id="zu-ios-009-2"></a>Ein abgebrochener oder unvollständiger Abgleich gilt nicht mehr als
  vollständig und entfernt nichts aus dem Zwischenspeicher.
  Test: [IOS-009](TESTCASES.md#ios-009).
- Wechselst du das Semester, zeigen Veranstaltungen und Vorlesungsverzeichnis
  nicht mehr kurz die Einträge des vorigen Semesters. Die Ergebnisse einer
  früheren Suche ersetzen nicht mehr die der neuen.
- Eine Teilnehmerliste, die nicht vollständig ankam, zeigt einen Fehler, statt
  als ganze Liste in den CSV-Export zu gehen.
- <a id="zu-ios-009-1"></a>Konnten Termine, Stundenplan, Nachrichten, Ankündigungen oder Teilnehmende
  nicht geladen werden, sagt die App das und bietet einen neuen Versuch an,
  statt eine leere Liste zu zeigen.
  Test: [IOS-009](TESTCASES.md#ios-009).
- <a id="zu-ios-010-1"></a>„Stundenplan als PDF“ und das Drucken wechseln zum Stundenplan und warten,
  bis er geladen ist. Der Druckdialog erscheint auch auf dem iPad. Der
  Kalenderexport enthält genau die Termine aus der Liste und kennzeichnet
  ausfallende Sitzungen.
  Test: [IOS-010](TESTCASES.md#ios-010).
- <a id="zu-ios-007-1"></a>Die Suche in den Nachrichten bleibt auch ohne Treffer sichtbar. Weiterleiten
  lässt sich eine Nachricht erst, wenn ihr Text geladen ist.
  Test: [IOS-007](TESTCASES.md#ios-007).
- <a id="zu-ios-011-1"></a>Unter „Dateien“ erscheinen auch persönliche Dateien und alle Semester, und
  eine hochgeladene Datei steht sofort in der Liste.
  Test: [IOS-011](TESTCASES.md#ios-011).
- Der Mensaplan wechselt um Mitternacht zum neuen Tag und lädt beim
  Herunterziehen neu.
- <a id="zu-ios-004-1"></a>Setzt du die Startseite auf den Standard zurück und verschwindet dabei die
  Chat-Kachel, fragt die App vorher nach, weil sie die gespeicherten Chats
  löscht.
  Test: [IOS-004](TESTCASES.md#ios-004).
- Ein Treffer aus der Spotlight-Suche oder eine Übergabe per Handoff öffnet
  ihr Ziel auch dann, wenn die App dafür erst startet.
- Exportierte Dateien sind geschützt, solange das Gerät gesperrt ist: die
  Datenauskunft, die Teilnehmerliste, der Stundenplan und die Termine.
- Die Hilfen zu Profil und Ankündigungen beschreiben, was die App tatsächlich
  bietet.
- Liefert das Stud.IP ein unmögliches Datum, zeigt die App einen Fehler, statt
  bei jedem Öffnen der Termine, des Stundenplans oder der Dateien-App
  abzustürzen.
- Die Datenauskunft nennt die Personen, die du ausgeblendet hast, und deine
  eigenen Termine und Stundenplaneinträge.
- <a id="zu-ios-016-1"></a>Bleibt beim Senden einer Nachricht, einer Rundmail oder einer Ankündigung
  die Antwort von Stud.IP aus, sagt die App, dass sie trotzdem angekommen sein
  kann. Bevor sie noch einmal sendet, sieht sie in Stud.IP nach, damit nichts
  doppelt ankommt.
  Test: [IOS-016](TESTCASES.md#ios-016).
- Bleibt beim Einladen in einen neuen Chat die Antwort von Stud.IP aus, lassen
  sich die Eingeladenen nicht mehr aus der Liste nehmen: Sie können schon im
  Chat sein und die erste Nachricht lesen.
- <a id="zu-ios-008-2"></a>Eine Chat-Nachricht, die beim ersten Versuch nicht ankam, geht beim nächsten
  Start der App und beim Zurückkehren in die App hinaus, nicht erst, wenn du
  wieder einen Chat öffnest.
  Test: [IOS-008](TESTCASES.md#ios-008).
- <a id="zu-ios-008-3"></a>Während eine Chat-Nachricht noch unterwegs ist, lässt sich die nächste schon
  senden.
  Test: [IOS-008](TESTCASES.md#ios-008).
- <a id="zu-ios-001-3"></a>Beim Verbinden steht die Adresse der Hochschule immer vollständig und in
  lesbarer Größe da. Eine lange bricht um, statt zu schrumpfen und ihr Ende zu
  verlieren: Daran erkennst du, wem die Seite gehört.
  Test: [IOS-001](TESTCASES.md#ios-001).
- Der Ablaufplan einer Veranstaltung bleibt nicht mehr beim Laden stehen, ein
  im Vorlesungsverzeichnis gewähltes Semester bleibt beim Wechsel des Bereichs
  erhalten, und VoiceOver liest die Beschreibung einer Veranstaltung vor statt
  nur ihrer Überschrift.
- <a id="zu-ios-011-2"></a>Dateien hochladen: Ein Balken zeigt den laufenden Vorgang. Schlägt er fehl,
  erfährst du das auch, wenn du den Ordner schon verlassen hast. Ein nicht
  hochgeladener Scan bleibt erhalten, bis du ihn geteilt oder verworfen hast.
  Unter Veranstaltungen bietet ein Ordner kein Hochladen mehr an, das dort
  nicht möglich ist.
  Test: [IOS-011](TESTCASES.md#ios-011).
- „Als gelesen markieren“ in den Nachrichten betrifft nur noch, was die Liste
  gerade zeigt. Bei einer laufenden Suche wurde bisher der ganze Bereich als
  gelesen markiert.
- Ohne Verbindung erkennen die Nachrichten deine eigenen: Sie stehen unter
  „Gesendet“, zählen nicht als ungelesen und bieten kein Antworten, Melden
  oder Ausblenden an.
- Mensa: Die Wochenansicht zeigt alle Hinweise zu einem Gericht, auch
  Allergene, die Karte auf der Startseite nennt die Zahl der weiteren.
  VoiceOver liest Kategorie und alle Hinweise vor.
- Deine Initialen oben in der Leiste sind in jedem Farbschema gut lesbar.
- <a id="zu-ios-019-1"></a>Endet deine Anmeldung ohne dein Zutun, verschwinden auch angeheftete
  Veranstaltungen und die Anordnung der Startseite vom Gerät.
  Test: [IOS-019](TESTCASES.md#ios-019).
- Brichst du eine Anmeldung im letzten Moment ab, meldet die App den dabei
  noch ausgestellten Zugang an der Hochschule wieder ab, wo diese das
  unterstützt.
- <a id="zu-ios-021-2"></a>Eine falsch gehende Uhr auf dem Gerät beendet die Anmeldung an Hochschulen
  mit App-Prüfung nicht mehr.
  Test: [IOS-021](TESTCASES.md#ios-021).
- <a id="zu-ios-010-2"></a>Stundenplan: Veranstaltungen zur selben Zeit stehen nebeneinander, in der
  App, im PDF und im Ausdruck. Bisher verdeckte eine die andere.
  Test: [IOS-010](TESTCASES.md#ios-010).
- Terminerinnerungen und das Widget werden auch im Hintergrund aufgefrischt.
  Fällt ein Termin aus, erinnert dich die App nicht mehr daran, auch wenn du
  sie zwischendurch nicht geöffnet hast (sofern die Hintergrund-Aktualisierung
  an ist).
- Unterordner behalten den Namen, den ihr Ersteller ihnen gegeben hat.
  Bisher verschwand ein Anfang wie „WS24.1“ als vermeintliche Kursnummer,
  und zwei Ordner hießen gleich. Dateinamen lassen sich nicht mehr so
  tarnen, dass ihre Endung falsch erscheint.
- Verlinkt die Hochschule ihre Mensa, ohne den Speiseplan für die App
  freizugeben, erscheint der Link in den Einstellungen.
- In den Protokollen des Geräts steht nicht mehr im Klartext, an welcher
  Hochschule du angemeldet bist.
- Lässt eine Veranstaltung die App ihre Termine nicht lesen, hält das die
  übrigen nicht mehr auf: Gelöschte Termine verschwinden wieder. Einen
  Eintrag im Stundenplan, den die App nicht lesen kann, hält sie nicht mehr
  für gelöscht.
- Blubber: Eine Nachricht, die du während des Aktualisierens sendest,
  verschwindet nicht mehr kurz. Ältere Nachrichten laden auch dann, wenn
  gerade aktualisiert wird. Gibt es einen angefangenen Chat in Stud.IP nicht
  mehr, beginnt der nächste Versuch neu, und dein Text bleibt erhalten.
- Bricht die Verbindung beim Hochladen einer Datei ab, sieht die App im
  Ordner nach, ob die Datei angekommen ist, statt sie ein zweites Mal
  hochzuladen. Reicht der Speicher für eine neue Fassung einer Datei nicht,
  bleibt die alte lesbar.
- Eine exportierte Kalenderdatei bleibt lesbar, auch wenn ein Termin in
  Stud.IP vor seinem Beginn endet.
- Nach dem Abmelden weckt iOS die App nicht mehr im Hintergrund.
- Unter Einstellungen, Über, Lizenz stehen jetzt auch die Lizenztexte der
  eingebundenen Komponenten.
- Texte, Hilfe und Datenschutzangaben beschreiben, was die App wirklich tut:
  die Karten einer Veranstaltung, die Kamera auch für den QR-Code, den
  Inhalt einer Meldung. Dazu einheitliche Begriffe. Auf Geräten, die weder
  Deutsch noch Englisch eingestellt haben, erscheinen Widget und
  Dateien-Anbindung wie die App auf Englisch
- Die iPhone-Suche findet Veranstaltungen, Ankündigungen und Dateien schon nach
  dem ersten Besuch der App, nicht erst nach ihrem nächsten Start. Öffnest du
  einen Verbindungslink, während die App startet, geht er nicht mehr verloren.
- Veranstaltungsseite: Ziehst du nach unten, fragt die App die Veranstaltung neu
  ab, auch nach einem Fehler. Kommst du von einer Unterseite zurück, bleibt der
  Inhalt stehen. Die Liste der Teilnehmenden lässt sich nach einem Fehler neu
  laden. Gibt es eine Veranstaltung aus dem Verzeichnis nicht mehr, sagt die App
  das, statt die Internetverbindung zu nennen.
- Verzeichnis: Ein Studienbereich zeigt alle seine Veranstaltungen, auch solche,
  die neben weiteren Unterbereichen stehen. Findet die Suche mehr als 30
  Treffer, weist die App darauf hin.
- Export: Die Liste der Teilnehmenden hat deutsche Überschriften und Rollen, und
  Umlaute erscheinen in Tabellenprogrammen richtig. Exportierte Termine nennen
  Thema und Art der Sitzung. Lässt sich eine Datei nicht erstellen, sagt die App
  das.
- <a id="zu-ios-010-3"></a>Stundenplan als PDF und im Druck: Raum und Rhythmus stehen auch bei kurzen
  Veranstaltungen dabei, kurze Termine verdecken den nächsten nicht mehr, und
  der heutige Tag ist nicht hervorgehoben. Fehlt der App noch dein Profil, sagt
  der Stundenplan das, statt leer zu erscheinen.
  Test: [IOS-010](TESTCASES.md#ios-010).
- <a id="zu-ios-018-1"></a>Kalender abonnieren: Die App fragt nach, bevor sie den Schlüssel zurücksetzt,
  und bestätigt es danach. Kann der iOS-Kalender ein Stud.IP nicht abonnieren,
  sagt sie das. Erinnerungen vor Terminen kommen auch nach einem Wechsel der
  Zeitzone zur richtigen Zeit, und das Widget zeigt Titel ohne
  Veranstaltungsnummer.
  Test: [IOS-018](TESTCASES.md#ios-018).
- Ankündigungen: Was du auf der Seite einer Veranstaltung öffnest, gilt auch auf
  der Startseite als gelesen, und beim Aktualisieren bleibt die Liste stehen.
  Ein Speiseplan, der nicht geladen werden konnte, wird beim nächsten Anzeigen
  erneut geholt. Beim Sortieren der Kacheln behalten gerade leere Kacheln ihren
  Platz.
- Dateien: Ein fertiger Scan schließt sich nicht mehr durch Wischen, die
  Semester der Listen stehen nach Datum statt nach Namen, ältere Semester
  bleiben auch bei vielen Dateien gefüllt, und gelöschte persönliche Ordner
  verschwinden aus dem Speicher. Courseware: VoiceOver nennt Bilder ohne
  Beschreibung beim Dateinamen, das Öffnen einer Datei zeigt eine Ladeanzeige,
  und selbst gewählte Schriftfarben sind auch im dunklen Modus lesbar.
- Nachrichten: Die Liste bleibt beim Aktualisieren stehen, der Text einer
  Nachricht wartet nicht mehr auf die Gelesen-Markierung, und Gelesenes springt
  nicht auf ungelesen zurück. Lassen sich Nachrichten nicht als gelesen
  markieren, sagt die App das. Antworten zeigen den Namen statt einer Kennung,
  ausgeblendete Personen verschwinden sofort und stehen mit Namen in den
  Einstellungen, und Abbrechen fragt auch nach, wenn nur Empfänger:innen gewählt
  sind.
- Meldungen: Hat eine Hochschule keine Support-Adresse hinterlegt, nennt der
  Entwurf an den Support von Stud.App jetzt die Hochschule. Die
  Datenschutzhinweise in der App sagen das auch.
- Hat eine Hochschule Schwarz, Weiß oder Grau als Farbe hinterlegt, bleiben die
  Kursfarben unterscheidbar.
- <a id="zu-ios-017-1"></a>Chats und Forum: Ein angefangener Text bleibt stehen, wenn du den Chat oder
  die Diskussion verlässt oder eine Nachricht bearbeitest. Der neue Chat fragt
  vor dem Schließen nach, das Einladen einer Person ebenso. Kommt eine Nachricht
  nicht an, kannst du sie sofort erneut senden oder verwerfen. Eine Suche ohne
  Antwort zeigt einen Fehler statt „Nichts gefunden“, und jede Fehlermeldung
  nennt die Aktion, die nicht geklappt hat. Der Sprung zu den ungelesenen
  Nachrichten kommt sofort statt erst nach dem Laden.
  Test: [IOS-017](TESTCASES.md#ios-017).
- <a id="zu-ios-014-3"></a>Texte aus Stud.IP (Ankündigungen, Nachrichten, Forum, Termine, Courseware)
  folgen jetzt der eingestellten Schriftgröße, und E-Mail-Adressen darin lassen
  sich antippen.
  Test: [IOS-014](TESTCASES.md#ios-014).
- Einstellungen: Die App sagt, wenn dir für Benachrichtigungen die Erlaubnis
  fehlt oder dein Stud.IP-Profil noch keine passende Sprache liefert. Ohne
  Mail-App zeigt auch „Barriere melden“ die Adresse. Beim Abmelden vergisst die
  App die Sprache des Stud.IP-Profils. Ein entferntes Profilbild verschwindet
  sofort.
- Datenexport: Sehr lange, noch nicht gesendete Nachrichten stehen im PDF jetzt
  vollständig statt abgeschnitten, und die App bleibt beim Vorbereiten
  bedienbar. Dateien zum Teilen (Datenexport, Stundenplan, Termine,
  Teilnehmendenliste) löscht die App, sobald du das Teilen-Fenster schließt.
- Barrierefreiheit: Die Leiste zum Auswählen und die Hilfetexte wachsen mit
  großer Schrift, die Hilfe lässt sich scrollen. Das Leeren-Symbol im Suchfeld
  ist leichter zu treffen. VoiceOver liest die Anzahl an den Karten und die
  E-Mail-Adresse im Profil vor.
- Blubber: Direkt nach dem Anmelden kennt der Chat dich auch dann, wenn dein
  Profil noch nicht gespeichert ist: Eigene Nachrichten lassen sich nicht mehr
  melden, und das Senden erkennt sie wieder.

<a id="v1.0.2"></a>

## [1.0.2] – 2026-11-08

### Hinzugefügt

- Der Blubber-Block in Aktuelles trägt eine Überschrift mit Pfeil wie die
  anderen Blöcke.

### Geändert

- Ausgeblendete Personen bleiben überall außen vor, nicht nur im Postfach und
  im geöffneten Chat: Die Nachrichtenkachel in Aktuelles zeigt weder Betreff
  noch Text von ihnen und zählt sie nicht mit, die Blubber-Liste zeigt ihre
  Kommentare nicht in der Vorschau, die Zähler ungelesener Kommentare in
  Liste, Kurskachel und Aktuelles lassen sie aus, und die Mitteilungen über
  Neues melden nicht, was sie getan haben.
- Das Widget mit den nächsten Sitzungen wechselt genau zu Beginn und Ende
  jeder Sitzung statt erst zur nächsten vollen Stunde und zeigt nach jeder
  Synchronisierung den neuen Stand. Der Hinweis zum Aktualisieren erscheint,
  wenn die letzte erfolgreiche Synchronisierung mehr als 24 Stunden
  zurückliegt. Veranstaltung und Raum werden in allen Widget-Größen
  geschwärzt, solange das Gerät gesperrt ist, auch im Standby-Modus.
- Melden geht auch, wenn die Hochschule keine Support-Adresse hinterlegt hat:
  Die vorbereitete Mail geht dann an support@studapp2.de. Sie nennt weiter
  nur Art und Kennungen des Inhalts, und du schickst sie selbst ab. Der
  Datenschutztext nennt jetzt die E-Mails, die du selbst an
  support@studapp2.de schickst.

### Behoben

- Nach einer Neuinstallation entfernt die App beim ersten Start Anmeldedaten,
  Kalenderschlüssel und Gerätekennungen, die eine frühere Installation in der
  Keychain hinterlassen hat.
- Erinnerungen vor Terminen werden nacheinander neu geplant, sodass keine
  Erinnerung an einen überholten Termin übrig bleibt.
- Ein Download, der erst nach dem Abmelden fertig wird, landet nicht mehr im
  Zwischenspeicher.
- Bilder in Courseware-Texten werden wieder angezeigt, auch wenn Stud.IP der
  Bilddatei eigene Warnmeldungen voranstellt. Statt „Bild nicht geladen“ führt
  ein Bild, das die App nicht laden kann, zur Seite im Web. Als Bildtext
  erscheint keine Dateiadresse mehr.
- Verlinkte Dateien in Courseware-Texten tragen das Dateisymbol aus dem
  Dateibereich und öffnen sich in der App statt im Browser.
- Steht in einem Courseware-Text ein Bild in einer Tabelle neben dem Text,
  erscheint es an seiner Stelle, und der Text darunter nutzt die volle Breite
  statt einer schmalen Spalte.
- Das eigene Profilbild aus Stud.IP erscheint in der Übersicht. Bisher standen
  dort immer die Initialen.

<a id="v1.0.1"></a>

## [1.0.1] – 2026-11-07

### Hinzugefügt

- Antwortet eine Adresse, hat aber keine nutzbare Stud.App-Verbindung, sagt
  der Verbindungsbildschirm, dass diese Hochschule noch nicht dabei ist, und
  bietet „Anbindung wünschen“ an. Der Knopf öffnet eine vorbereitete Mail an
  support@studapp2.de mit der Adresse; gesendet wird erst, wenn du sie
  abschickst.

<a id="v1.0.0"></a>

## [1.0.0] – 2026-11-02

### Hinzugefügt

- Erste Version von Stud.App für das iPhone: Veranstaltungen, Termine,
  Dateien, Ankündigungen, Nachrichten und Blubber aus dem Stud.IP deiner
  Hochschule. Welche Funktionen erscheinen, legt die Hochschule über ihr
  `app-connect`-Plugin fest.
- Verbinden: den QR-Code aus *Profil → Einstellungen → Stud.App Verbindung*
  scannen – der Code gilt fünf Minuten und nur einmal –, die Adresse des
  Stud.IP eintippen oder im Browser anmelden. Die App zeigt Name und Adresse
  der Hochschule zum Prüfen; danach steht das Gerät in deren Geräteliste.
- Die Anmeldung läuft im Browser bei der Hochschule (OAuth 2.0 mit PKCE): Die
  App sieht das Passwort nie, der Token liegt in der iOS-Keychain.
- Wird das Gerät in Stud.IP entfernt, löscht die App die Daten dieser
  Hochschule und bittet, sie neu zu verbinden.
- Fünf Tabs in der Tableiste des Systems (ab iOS 26 schwebend): Aktuelles,
  Termine, Dateien, Nachrichten und Veranstaltungen. Das Profilbild in
  Aktuelles und das Kopfmenü öffnen die Einstellungen im Vollbild.
- Der Startbildschirm „Aktuelles“: die nächsten Sitzungen mit der kommenden
  hervorgehoben, darunter die Blöcke deiner Wahl – Ankündigungen, Nachrichten,
  Dateien, Mensa und angepinnte Veranstaltungen als Kacheln in ihrer
  Kursfarbe.
- Veranstaltungen je Semester mit Kursfarben, Teilnehmenden und Suche; das
  Verzeichnis durchsucht das Vorlesungsverzeichnis der Hochschule.
- Die Kursseite beginnt mit einem Kopf in der Kursfarbe, darunter die nächste
  Sitzung und der Ablaufplan, dann Kacheln für Lehrende, Teilnehmende, Dateien
  und Ankündigungen, jede auf einer eigenen Seite. Sie zeigt die Zahl der
  Teilnehmenden.
- Anmelden geht über Stud.IP, und die App verfolgt die Anmeldung: Warteliste
  und Losverfahren können Tage dauern – sie meldet sich, wenn der Platz da
  ist.
- Die Courseware einer Veranstaltung lesen, wenn die Hochschule sie
  bereitstellt.
- Ankündigungen der Veranstaltungen gebündelt lesen und als gelesen markieren,
  auch alle auf einmal. Lehrende und Tutorinnen bearbeiten und löschen die
  Ankündigungen ihrer Veranstaltungen; über jede Anfrage entscheidet Stud.IP,
  eine Ablehnung wird angezeigt.
- Farbschemata unter Einstellungen → Erscheinungsbild: das eigene der
  Hochschule (aus ihrem app-connect-Erscheinungsbild), Aurora und neun
  weitere, jedes mit Kurstönen nach Stud.IP-Farbgruppe und kontraststärkeren
  Varianten für den barrierearmen Modus. Die Wahl bleibt nach dem Abmelden.
- Die Farbe einer Veranstaltung lässt sich in der App ändern – aus der Liste,
  von der Kursseite oder aus dem Stundenplan. Die Wahl bleibt auf dem Gerät,
  übergeht die Stud.IP-Farbe und verschwindet beim Abmelden.
- Stundenplan und Termine mit Wochenansicht und Ablaufplan; das Aktionsmenü
  sichert oder druckt den Plan als PDF, mit dem Semester im Titel.
- Kalender-Abonnement: Die App übergibt den Stundenplan als iCal-Feed an die
  Kalender-App – den persönlichen Schlüssel holt sie bei der Hochschule ab,
  wenn ihr app-connect das anbietet, sonst trägst du den Schlüssel
  von der Veröffentlichungsseite ein. Das Abo läuft nach dem Abmelden weiter, und der
  Schlüssel lässt sich zurücksetzen.
- In Stud.IP abgesagte Sitzungen sind als ausgefallen gekennzeichnet und
  werden als nächste Sitzung übersprungen – in Aktuelles, auf der Kursseite
  und im Widget.
- Der Raum einer Sitzung öffnet Apple Karten oder den Raumfinder der
  Hochschule, wenn ihr app-connect die Orte der Termine meldet; sonst bleibt
  der Raum einfacher Text.
- Erinnerungen vor Terminen (Einstellungen → Mitteilungen & Aktualisierung):
  eine lokale Mitteilung 10, 30 oder 60 Minuten vor jeder Sitzung der nächsten
  zwei Wochen, mit Veranstaltung, Beginn und Raum; ausgefallene Sitzungen
  bekommen keine. Voreingestellt aus; das Abmelden nimmt jede geplante
  Erinnerung zurück.
- Die Dateien der Veranstaltungen als Ordner, mit Details und Vorschau,
  Download, Teilen und Upload; zuletzt geöffnete Dateien stehen in Aktuelles.
- Dokumentenscanner: fotografieren, weitere Seiten sammeln, als PDF
  hochladen. Die Texterkennung läuft auf dem Gerät.
- Einbindung in die Dateien-App: Die Ordner der Veranstaltungen erscheinen
  dort als eigener Anbieter.
- Die Nachrichten des Stud.IP-Postfachs lesen, nach ungelesenen filtern, als
  gelesen markieren, schreiben und versenden.
- Der Blubber-Chat, freiwillig über die Kachel „Blubber-Chats“ eingeblendet:
  Stream, Direktchats und die Chats der Veranstaltungen, schreiben, eigene
  Nachrichten bearbeiten und suchen.
- Der Mensa-Speiseplan über OpenMensa und die Links der Hochschule, wenn ihr
  app-connect sie meldet.
- Ein Widget für den Startbildschirm mit den nächsten Sitzungen, deren
  Terminpunkte dieselbe Stud.IP-Palette nutzen wie die App.
- Aktualisierung im Hintergrund mit lokalen Mitteilungen über Neues.
- Die Einstellungen sind in Seiten gegliedert: Profil, Schnellzugriff
  (Hilfethemen, Support und Links der Hochschule), Erscheinungsbild,
  Mitteilungen und Aktualisierung, Datenschutz, App-Sprache, dann Rechtliches
  und Daten, Konto und Über. Die Datenschutzseite trägt einen Schalter für die
  iPhone-Suche, der den Spotlight-Index der App leert oder neu aufbaut, und
  zeigt den Stand der Berechtigungen für Mitteilungen und Kamera.
- Die Sprache der App: wie das Gerät, Deutsch, Englisch oder wie im
  Stud.IP-Profil.
- Datenexport als JSON und als PDF mit Deckblatt – Erstellungsdatum,
  Hochschule, die Zahl der Einträge je Abschnitt und das, was nicht im Export
  steht und warum – sowie „Alle lokalen Daten löschen“.
- Keine Käufe, keine Werbung, keine Tracking- oder Analysebibliotheken; die
  App erhebt keine Nutzungsdaten. Die Datenschutzseite verweist auf die
  Datenschutzerklärung der App und, wo die Hochschule eine nennt, auf ihre.
- Barrierefreiheit nach WCAG 2.2 AA: VoiceOver, Dynamic Type bis zu den
  größten Stufen, Reduce Motion, Reduce Transparency und ein zusätzlicher
  barrierearmer Modus.
- Einstellungen → Über nennt den Autor und zeigt die Lizenz
  (GPL-3.0-or-later mit Zusatzbedingungen nach Abschnitt 7) samt der
  vollständigen Lizenztexte, darunter einen kurzen Hinweis zu Urheber,
  Lizenz, Weitergabe und Gewährleistung.
- Lizenz: GPL-3.0-or-later mit Zusatzbedingungen nach Abschnitt 7
  (`SUPPLEMENTAL-TERMS.txt`): Die rechtlichen Hinweise behalten die Nennung
  „Stud.App von Bodo Steffen“ und den Lizenzhinweis, Ort und Gestaltung sind
  frei. Geänderte Fassungen sind als solche zu kennzeichnen.

## English

All notable changes to this project are documented in this file. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the
project follows [Semantic Versioning](https://semver.org/).

<a id="v1.1.0-en"></a>

### [1.1.0] – 2026-12-22

To try it out: [test cases for 1.1.0](TESTCASES.md#v1.1.0-en)

#### Added

- <a id="zu-ios-006-1-en"></a>Courseware appears as its authors designed it. Texts keep their tables,
  figures and picture sizes, and pictures stay in place, also next to text.
  In dark mode the colours adapt so that everything stays readable. Eye
  catchers, key points, timelines and typewriter blocks show their colours,
  icons and fonts. Charts, galleries, flash cards, before/after comparisons
  and image maps open right in the app. Half-width sections sit side by side
  on the iPad. Formulas are typeset, also offline; LTI content and drawings on a
  canvas still open in the browser.
  Test: [IOS-006](TESTCASES.md#ios-006-en).
- <a id="zu-ios-013-1-en"></a>The app runs on the iPad at full size: a sidebar with the five sections
  replaces the tab bar there, long texts and forms keep a readable width, and the
  settings open as a window in the centre. The sidebar can be collapsed and
  opened again with the button at the top left. In a narrow window the tab bar
  appears. What you are writing or have open stays when the layout changes.
  Test: [IOS-013](TESTCASES.md#ios-013-en).
- <a id="zu-ios-002-1-en"></a>A Stud.IP installed below a path of its host (such as
  `https://example.org/studip/`) can be connected: the app reads the base path
  from the QR code, the connect link (`path`) and a typed address
  (`example.org/studip`, also from an address copied from the browser such as
  `https://example.org/studip/dispatch.php/start`), asks the discovery below
  that path and identifies the instance by host and base path. Existing connections at the root of a
  host keep their id (sys-cr/app-connect#6).
  Test: [IOS-002](TESTCASES.md#ios-002-en).
- If your account is blocked for the app, or the institution keeps admin and
  root accounts out, the app says so after signing you out and already while
  connecting, and names Stud.IP in the browser as the way that stays open.
  Until now only a connection error appeared (sys-cr/app-connect#61).
- If the institution has set a notice, such as that the app is not an offer of
  the institution, the app shows it once after connecting and asks you to
  confirm it. If you already confirmed it in Stud.IP when creating the QR code,
  the app does not ask again. It returns only when the institution changes the
  text or you delete all local data (sys-cr/app-connect#66).
- <a id="zu-ios-020-1-en"></a>When a request fails for good because of an error in Stud.IP or in the app,
  the app shows the HTTP status, the error code and a reference. You can copy
  the details or, if your institution names a support address, open a mail to
  support right away. The same error shows up at most every 15 minutes, and
  maintenance breaks never do. So that support can trace the error, the app
  sends its version number with its requests to the interface of your Stud.IP
  (data, connection, sign-in and downloads, also from the Files app), nothing
  about you or your device (sys-cr/app-connect#65).
  Test: [IOS-020](TESTCASES.md#ios-020-en).
- <a id="zu-ios-005-1-en"></a>A course's forum opens in the app, from Stud.IP 6.1 on and as far as the
  Stud.IP offers it to the app: search and sort discussions, narrow them down
  to unread ones, read posts, reply, quote and react with emojis. Closed and
  pinned discussions are marked. Where the Stud.IP does not offer the forum or
  is older, the app leads to the forum on the web.
  Test: [IOS-005](TESTCASES.md#ios-005-en).
- <a id="zu-ios-005-2-en"></a>The "Forum" tile above the course list shows the discussions of all current
  courses in one list, newest first. It can be narrowed down to discussions you
  have posted in or subscribed to in Stud.IP.
  Test: [IOS-005](TESTCASES.md#ios-005-en).
- <a id="zu-ios-005-3-en"></a>The forum, its tiles and its widget appear only if the institution has switched the forum on in
  app-connect (`APP_CONNECT_FEATURE_FORUM`, from app-connect 1.3.1 on, off by
  default).
  Tests: [IOS-005](TESTCASES.md#ios-005-en), [IOS-023](TESTCASES.md#ios-023-en).
- <a id="zu-ios-005-4-en"></a>The "New in the forums" widget for the Latest tab shows the three discussions
  with the newest posts and marks unread ones. It leads straight into the
  discussion or to the forums of all courses. Switch it on with "Add widget".
  Test: [IOS-005](TESTCASES.md#ios-005-en).
- <a id="zu-ios-005-5-en"></a>Whoever posted anonymously stays anonymous in quotes too. People can be
  hidden in the forum as in Blubber and in messages, and posts reported.
  Test: [IOS-005](TESTCASES.md#ios-005-en).
- The data export and the app's privacy text name the forum posts stored on
  the device. The export also has chat messages not sent yet and an unfinished
  chat.
- The course list and the "Current course" widget on the home screen show the
  picture a course has in Stud.IP. Without one, its initials stand on the
  course colour as before.
- <a id="zu-ios-021-1-en"></a>App authenticity check: when a university requires the app check of
  app-connect, the app proves with App Attest, when connecting by QR code and
  in the browser, that it is Stud.App from the App Store, and signs every
  renewal of its access with that key. At the browser sign-in the app names its
  device right at the code exchange. Universities without the check notice
  nothing, and the app does not talk to Apple for them. When a university
  refuses the app, the app says whether it needs an update or cannot prove
  itself. Notice "Protection against copied apps" in the guide and a paragraph
  in the privacy policy.
  Test: [IOS-021](TESTCASES.md#ios-021-en).

#### Changed

- <a id="zu-ios-012-1-en"></a>The settings start with the pages for appearance, notifications, privacy and
  language; the quick access follows below. It shows the tiles of your university
  first, such as campus management, library and support, then help, support and
  the new tile for the website of Stud.App.
  Test: [IOS-012](TESTCASES.md#ios-012-en).
- The profile card in the settings shows your Stud.IP profile picture instead
  of your initials. Without a picture of your own it is the Stud.IP default avatar.
- The announcement sync checks with a single request whether the Stud.IP can
  deliver changes only, instead of one per course. This saves the server many
  refused requests.
- <a id="zu-ios-012-2-en"></a>The link to the website under About tells the site that the visit comes from
  the app and, when the app runs in English, the language. The site then shows
  a voluntary donation prompt. The link carries nothing about you or your
  device.
  Test: [IOS-012](TESTCASES.md#ios-012-en).
- The name of a Blubber channel appears in the header exactly as it was
  written. Until now characters in it could be read as formatting or a link.
- <a id="zu-ios-007-2-en"></a>Messages show who sent them: the inbox names the sender under the subject,
  the message itself above the time. Your own messages leave it out, and the
  search finds messages by sender too.
  Test: [IOS-007](TESTCASES.md#ios-007-en).
- <a id="zu-ios-007-3-en"></a>The course search finds the course number and the lecturers too. The app asks
  for the lecturers' names only when you search and does not store them on the
  device.
  Test: [IOS-007](TESTCASES.md#ios-007-en).

#### Fixed

- <a id="zu-ios-015-1-en"></a>Settings: when you take the notification permission away in the iOS
  settings, the switches in the app read "off" and say why. They kept reading
  "on" although nothing arrived any more. Once you allow notifications again,
  your earlier choice counts.
  Test: [IOS-015](TESTCASES.md#ios-015-en).
- Signing out no longer hangs when the notification centre of the iPhone does
  not answer.
- Cancelling the sign-in in the browser can no longer crash the app
  (AppAuth 3.1).
- If you chose English for the app in the iOS settings and use Stud.IP in
  English too, that choice stays when you turn off following the Stud.IP
  language.
- <a id="zu-ios-014-1-en"></a>At very large text sizes texts stay readable: words no longer break in the
  middle, titles, notices and the semester picker are no longer cut off, and in
  the course and file lists the text takes the full width below the icon.
  Test: [IOS-014](TESTCASES.md#ios-014-en).
- <a id="zu-ios-014-2-en"></a>Times in the schedule list and in a course's schedule no longer wrap, neither
  with "AM" and "PM" nor at very large text sizes. There the time stands above
  the title.
  Test: [IOS-014](TESTCASES.md#ios-014-en).
- The next sessions on the home screen, the back buttons and the menu in a
  Blubber chat are easier to tap. VoiceOver reads each session as one element.
- <a id="zu-ios-001-1-en"></a>After signing in, the app shows the institution's colours right away, not
  only after the next start.
  Test: [IOS-001](TESTCASES.md#ios-001-en).
- <a id="zu-ios-001-2-en"></a>After signing in, the "Recent files" tile on the home screen fills on its
  own, not only after the files section is opened. Until then it says that the
  files are being loaded.
  Test: [IOS-001](TESTCASES.md#ios-001-en).
- After signing in, the "Current course" tile on the home screen appears as
  soon as the courses are loaded, not only after switching sections.
- The timetable loads right after signing in, not only when it is opened.
- The widget with the next event no longer crashes when several events are
  ahead. It names the day when the event is not today. On the lock screen a
  countdown runs in the last hour before the start.
- <a id="zu-ios-008-1-en"></a>When only the server’s answer was lost, the app does not send a Blubber
  message a second time, not even after a restart or when the clock is wrong.
  A new chat and its first message are not created twice either: an unfinished
  chat is back in the form, where you can continue or discard it, even after
  you closed the form or quit the app. Its text is fixed once Stud.IP may have
  it. While the last attempt is still running, the form waits for it; before
  discarding, the app says that a chat already created stays in Stud.IP.
  Removing the chat card removes the unfinished chat as well. Two messages
  with the same text both arrive.
  Test: [IOS-008](TESTCASES.md#ios-008-en).
- When the device cannot make the authenticity check for a day, the app asks
  the university without it. If the university requires the check, the app says
  that you need to connect again instead of looking offline for good.
- When two attempts to connect overlap, the stored authenticity check always
  belongs to the stored sign-in. An aborted sign-in leaves neither the device
  ID nor the key of the check behind either.
- <a id="zu-ios-003-1-en"></a>After signing out, a request that is still running no longer writes data of
  the previous account to the device. This includes the profile, folders and
  the calendar key. Every way out of the app also signs the
  device out at the server, and so does a cancelled or replaced sign-in,
  even if you quit the app half-way or signed in to another university right
  after it.
  Tests: [IOS-003](TESTCASES.md#ios-003-en), [IOS-022](TESTCASES.md#ios-022-en).
- <a id="zu-ios-009-2-en"></a>A cancelled or incomplete sync no longer counts as complete and removes
  nothing from the cache.
  Test: [IOS-009](TESTCASES.md#ios-009-en).
- When you switch the semester, courses and the course catalogue no longer
  briefly show the entries of the previous one. The results of an earlier
  search no longer replace those of the new one.
- A list of participants that did not arrive completely shows an error instead
  of going into the CSV export as the whole list.
- <a id="zu-ios-009-1-en"></a>When events, timetable, messages, announcements or participants could not be
  loaded, the app says so and offers another try instead of showing an empty
  list.
  Test: [IOS-009](TESTCASES.md#ios-009-en).
- <a id="zu-ios-010-1-en"></a>Saving as PDF and printing switch to the timetable and wait until it is
  loaded. The print dialog also appears on the iPad. The calendar export
  contains exactly the events in the list and marks cancelled sessions.
  Test: [IOS-010](TESTCASES.md#ios-010-en).
- <a id="zu-ios-007-1-en"></a>The search in the messages stays visible without a match. A message can be
  forwarded only once its text is loaded.
  Test: [IOS-007](TESTCASES.md#ios-007-en).
- <a id="zu-ios-011-1-en"></a>“Files” also shows personal files and all semesters, and an uploaded file is
  in the list at once.
  Test: [IOS-011](TESTCASES.md#ios-011-en).
- The canteen menu moves to the new day at midnight and reloads when you pull
  down.
- <a id="zu-ios-004-1-en"></a>When resetting the home screen to the default removes the chat tile, the app
  asks first, because this deletes the stored chats.
  Test: [IOS-004](TESTCASES.md#ios-004-en).
- A Spotlight result or a Handoff opens its target even when the app has to
  start for it.
- Exported files are protected while the device is locked: the data export,
  the list of participants, the timetable and the events.
- The help on the profile and the announcements describes what the app really
  offers.
- If Stud.IP delivers an impossible date, the app shows an error instead of
  crashing every time the dates, the timetable or the Files app is opened.
- The data export names the people you have hidden and your own calendar and
  timetable entries.
- <a id="zu-ios-016-1-en"></a>When Stud.IP does not answer while a message, a mass mail or an announcement
  is being sent, the app says that it may have arrived nevertheless. Before
  sending again it looks in Stud.IP, so nothing arrives twice.
  Test: [IOS-016](TESTCASES.md#ios-016-en).
- When Stud.IP does not answer the invitation to a new chat, the people
  invited can no longer be taken off the list: they may already be in the chat
  and read the first message.
- <a id="zu-ios-008-2-en"></a>A chat message that did not get through at first goes out when the app
  starts or comes back to the foreground, not only once you open a chat again.
  Test: [IOS-008](TESTCASES.md#ios-008-en).
- <a id="zu-ios-008-3-en"></a>While a chat message is still on its way, the next one can already be sent.
  Test: [IOS-008](TESTCASES.md#ios-008-en).
- <a id="zu-ios-001-3-en"></a>When connecting, the address of the university is always shown in full and
  in a readable size. A long one wraps instead of shrinking and losing its
  end, which tells you whose site it is.
  Test: [IOS-001](TESTCASES.md#ios-001-en).
- The schedule of a course no longer gets stuck while loading, a semester
  chosen in the course catalogue stays when you switch sections, and VoiceOver
  reads the description of a course instead of only its heading.
- <a id="zu-ios-011-2-en"></a>Uploading files: a bar shows that it is running. If it fails, you learn
  about it even after leaving the folder. A scan that was not uploaded stays
  until you have shared or discarded it. Under Courses, a folder no longer
  offers an upload that is not possible there.
  Test: [IOS-011](TESTCASES.md#ios-011-en).
- "Mark as read" in messages only affects what the list currently shows.
  During a search it used to mark the whole section as read.
- Without a connection, messages recognise your own: they are listed under
  "Sent", do not count as unread and offer no reply, report or hide.
- Canteen: the week view shows all notes on a dish, allergens included, and
  the card on the home page gives the number of further ones. VoiceOver reads
  the category and all notes.
- Your initials in the top bar are easy to read in every colour scheme.
- <a id="zu-ios-019-1-en"></a>When your sign-in ends without you signing out, pinned courses and the
  arrangement of the home page leave the device as well.
  Test: [IOS-019](TESTCASES.md#ios-019-en).
- If you cancel a sign-in at the last moment, the app also ends the access
  that was still issued, where the university supports it.
- <a id="zu-ios-021-2-en"></a>A wrong clock on the device no longer ends the sign-in at universities that
  check the app.
  Test: [IOS-021](TESTCASES.md#ios-021-en).
- <a id="zu-ios-010-2-en"></a>Timetable: courses at the same time stand side by side in the app, in the
  PDF and in print. One used to cover the other.
  Test: [IOS-010](TESTCASES.md#ios-010-en).
- Session reminders and the widget are also renewed in the background. When a
  session is cancelled, the app no longer reminds you of it, even if you have
  not opened it in between (as long as background refresh is on).
- Subfolders keep the name their author gave them. Until now a beginning
  like “WS24.1” was dropped as a supposed course number, and two folders
  looked the same. File names can no longer be disguised to show a wrong
  extension.
- When the university links its canteen without enabling the menu for the
  app, the link appears in the settings.
- The device logs no longer show in clear text which university you are
  signed in to.
- When one course does not let the app read its dates, the others no longer
  suffer: deleted dates disappear again. A timetable entry the app cannot
  read is no longer taken for deleted.
- Blubber: a message you send while the chat refreshes no longer disappears
  for a moment. Older messages load even while a refresh is running. When a
  chat you started no longer exists in Stud.IP, the next attempt starts anew
  and keeps your text.
- When the connection drops while a file uploads, the app looks in the
  folder whether the file arrived instead of uploading it a second time.
  When the storage is too full for a new version of a file, the old one
  stays readable.
- An exported calendar file stays readable even when a date in Stud.IP ends
  before it starts.
- After signing out, iOS no longer wakes the app in the background.
- Settings, About, License now also shows the license texts of the bundled
  components.
- Texts, help and privacy information describe what the app really does: the
  cards of a course, the camera also for the QR code, the content of a
  report. Terms are consistent. On devices set to neither German nor
  English, the widget and the Files integration appear in English like the
  app
- The iPhone search finds courses, announcements and files after your first
  visit to the app, not only after its next start. A connect link opened while
  the app starts is no longer lost.
- Course page: pulling down asks for the course again, also after an error. The
  content stays in place when you return from a page below. The list of
  participants can be loaded again after an error. If a course from the
  catalogue no longer exists, the app says so instead of blaming the internet
  connection.
- Course catalogue: a study area shows all of its courses, including those
  listed beside further areas. When the search finds more than 30 matches, the
  app says so.
- Export: the list of participants has headings and roles in your language, and
  umlauts appear correctly in spreadsheets. Exported events name the topic and
  kind of the session. If a file cannot be created, the app says so.
- <a id="zu-ios-010-3-en"></a>Timetable as PDF and in print: room and rhythm also appear for short courses,
  short slots no longer cover the next one, and today is not highlighted. If the
  app does not have your profile yet, the timetable says so instead of appearing
  empty.
  Test: [IOS-010](TESTCASES.md#ios-010-en).
- <a id="zu-ios-018-1-en"></a>Subscribing to the calendar: the app asks before it resets the key and
  confirms it afterwards. If the iOS Calendar cannot subscribe to a Stud.IP, the
  app says so. Reminders before events also arrive on time after a change of
  time zone, and the widget shows titles without the course number.
  Test: [IOS-018](TESTCASES.md#ios-018-en).
- Announcements: what you open on a course page also counts as read on the home
  screen, and the list stays visible while it refreshes. A canteen menu that
  could not be loaded is fetched again the next time it is shown. When you
  rearrange the tiles, tiles that are empty at the moment keep their place.
- Files: a finished scan can no longer be swiped away, the semesters in the
  lists are ordered by date instead of name, older semesters stay filled even
  with many files, and deleted personal folders disappear from the storage.
  Courseware: VoiceOver reads pictures without a description by their file name,
  opening a file shows a loading indicator, and custom text colours are readable
  in dark mode as well.
- Messages: the list stays visible while it refreshes, the text of a message no
  longer waits for the read mark, and read messages do not turn unread again. If
  messages cannot be marked as read, the app says so. Replies show the name
  instead of an identifier, hidden people disappear at once and appear by name
  in the settings, and cancelling also asks when only recipients have been
  chosen.
- Reports: if a university has not set up a support address, the draft to the
  Stud.App support now names the university. The privacy information in the app
  says so, too.
- Course colours stay distinguishable when a university has set black, white or
  grey as its colour.
- <a id="zu-ios-017-1-en"></a>Chats and forum: text you have started stays when you leave the chat or
  discussion or edit a message. The new chat asks before it closes, and so does
  inviting a person. If a message does not get through, you can send it again at
  once or discard it. A search without an answer shows an error instead of
  "Nothing found", and every error names the action that did not work. The jump
  to unread messages happens at once instead of after loading.
  Test: [IOS-017](TESTCASES.md#ios-017-en).
- <a id="zu-ios-014-3-en"></a>Text from Stud.IP (announcements, messages, forum, events, courseware) now
  follows the text size you have set, and email addresses in it can be tapped.
  Test: [IOS-014](TESTCASES.md#ios-014-en).
- Settings: the app says so when notifications are not allowed or your Stud.IP
  profile has no matching language yet. Without a mail app, "Report a barrier"
  shows the address, too. Signing out makes the app forget the language of the
  Stud.IP profile. A removed profile picture disappears at once.
- Data export: very long messages that have not been sent yet appear in full in
  the PDF instead of being cut off, and the app stays usable while it prepares
  the export. Files made for sharing (data export, timetable, events,
  participant list) are deleted as soon as you close the share sheet.
- Accessibility: the selection bar and the help texts grow with large text, and
  the help scrolls. The clear button in search fields is easier to hit.
  VoiceOver reads the counts on the cards and the email address in the profile.
- Blubber: right after signing in, the chat knows you even when your profile has
  not been stored yet: you can no longer report your own messages, and sending
  recognises them again.

<a id="v1.0.2-en"></a>

### [1.0.2] – 2026-11-08

#### Added

- The Blubber block on Latest carries a heading with a chevron like the other
  blocks.

#### Changed

- Hidden people are left out everywhere, not only in the inbox and the open
  chat: the messages tile on Latest shows neither subject nor text from them
  and does not count them, the Blubber list does not preview their comments,
  the unread comment counters of the list, the course tile and Latest leave
  them out, and the notifications about what is new do not announce what they
  did.
- The widget with the upcoming sessions switches exactly at the start and end
  of every session instead of at the next full hour and shows the new state
  after every sync. The refresh hint appears when the last successful sync is
  more than 24 hours old. Course and room are redacted in every widget size
  while the device is locked, StandBy included.
- Reporting works even when the university has set up no support address:
  the prepared email then goes to support@studapp2.de. It still names only
  the type and identifiers of the content, and you send it yourself. The
  privacy text now names the emails you send to support@studapp2.de
  yourself.

#### Fixed

- After a reinstall, the app removes on first launch the sign-in data,
  calendar keys and device identifiers a previous installation left in the
  keychain.
- Reminders before events are rescheduled one after another, so no reminder
  for an outdated date is left behind.
- A download that finishes only after sign-out no longer lands in the cache.
- Pictures in Courseware text show again, even when Stud.IP puts its own
  warnings in front of the picture file. Instead of "Bild nicht geladen", a
  picture the app cannot load leads to the page on the web. A file address
  no longer appears as the caption.
- Linked files in Courseware text carry the file icon of the files area and
  open in the app instead of the browser.
- A picture placed next to its text in a table of Courseware text appears in
  its place, and the text below uses the full width instead of a narrow
  column.
- Your own Stud.IP profile picture shows in the overview. Until now it always
  showed the initials.

<a id="v1.0.1-en"></a>

### [1.0.1] – 2026-11-07

#### Added

- When an address answers but has no usable Stud.App connection, the connect
  screen says that this university is not on board yet and offers "Request
  the connection". The button opens a prepared email to support@studapp2.de
  with the address; nothing is sent until you send it.

<a id="v1.0.0-en"></a>

### [1.0.0] – 2026-11-02

#### Added

- First release of Stud.App for iPhone: courses, events, files, announcements,
  messages and Blubber from your university's Stud.IP. Which features appear
  is up to the university and its `app-connect` plugin.
- Connecting: scan the QR code from *Profile → Settings → Stud.App connection*
  – the code is valid for five minutes and once only –, enter the address of
  your Stud.IP, or sign in in the browser. The app shows the university's name
  and address to check; the device then appears in its device list.
- The sign-in happens in the browser at the university (OAuth 2.0 with PKCE):
  the app never sees the password, and the token is kept in the iOS keychain.
- When the device is removed in Stud.IP, the app deletes that university's
  data and asks to connect again.
- Five tabs in the system tab bar (floating from iOS 26 on): Latest,
  Schedule, Files, Messages and Courses. The profile picture on Latest and
  the header menu open the settings full-screen.
- The home screen "Latest": upcoming sessions with the next one highlighted,
  then the blocks you choose – announcements, messages, files, mensa and
  pinned courses as tiles in their course colour.
- Courses per semester with course colours, participants and a search; the
  directory searches the university's whole course catalogue.
- The course page opens with a head in the course colour, the next session
  right below it and the schedule plan, then tiles for lecturers,
  participants, files and announcements, each on its own page. It shows the
  number of participants.
- Enrolling goes through Stud.IP, and the app follows the enrolment: a waiting
  list or a draw can take days – it tells you when the place comes through.
- Read the Courseware of a course where the university provides it.
- Read the announcements of your courses in one place and mark them as read,
  all at once as well. Lecturers and tutors edit and delete the announcements
  of their courses; Stud.IP decides each request, a refusal is shown.
- Colour schemes under Settings → Appearance: the university's own (from its
  app-connect branding), Aurora and nine more, each with course tones by
  Stud.IP colour group and increased-contrast variants for the low-barrier
  mode. The choice stays after sign-out.
- A course's colour can be changed in the app – from the course list, the
  course page or the timetable. The choice stays on the device, overrides the
  Stud.IP colour and is removed at sign-out.
- Timetable and course dates with a week view and the schedule plan; the
  action menu saves or prints the plan as a PDF, with the semester in the
  title.
- Calendar subscription: the app hands the timetable to the Calendar app as an
  iCal feed – it fetches the personal key from the university where its
  app-connect offers that, otherwise you enter the key from the
  publication page. The subscription continues after sign-out, and the key can
  be reset.
- Sessions cancelled in Stud.IP are marked as cancelled and skipped as the
  next session – on Latest, the course page and the widget.
- The room of a session opens Apple Maps or the university's room finder when
  the university's app-connect announces the places of course dates;
  otherwise the room stays plain text.
- Reminders before sessions (Settings → Notifications & refresh): a local
  notification 10, 30 or 60 minutes before each session of the next two weeks,
  naming the course, the start and the room; cancelled sessions get none. Off
  by default; sign-out withdraws every planned reminder.
- The files of your courses as folders, with details and a preview, download,
  sharing and upload; recently opened files appear on Latest.
- A document scanner: photograph, collect further pages, upload as a PDF. The
  text recognition runs on the device.
- Integration with the Files app: the folders of your courses appear there as
  a provider of their own.
- Read the messages of the Stud.IP inbox, filter for unread ones, mark them as
  read, and write and send messages.
- The Blubber chat, shown by choice through the "Blubber chats" tile: the
  stream, direct chats and the chats of your courses, writing, editing your
  own messages and searching.
- The canteen menu through OpenMensa and the university's links, where its
  app-connect announces them.
- A home screen widget with the upcoming sessions, whose event dots use the
  same Stud.IP palette as the app.
- Background refresh with local notifications about what is new.
- The settings are organised into pages: profile, quick access (help topics,
  the university's support and links), appearance, notifications and refresh,
  privacy, app language, then legal and data, account and about. The privacy
  page carries a switch for the iPhone search, which empties or rebuilds the
  app's Spotlight index, and shows the state of the notification and camera
  permissions.
- The app's language: like the device, German, English or as in your Stud.IP
  profile.
- A data export as JSON and as a PDF with a cover page – creation date,
  university, the number of entries per section and what is not in the export
  and why – and "Delete all local data".
- No purchases, no advertising, no tracking or analytics libraries; the app
  collects no usage data. The privacy page links the app's privacy policy and,
  where the university names one, theirs.
- Accessibility to WCAG 2.2 AA: VoiceOver, Dynamic Type up to the largest
  sizes, Reduce Motion, Reduce Transparency and an additional low-barrier
  mode.
- Settings → About names the author and shows the license
  (GPL-3.0-or-later with additional terms under section 7) with the full
  license texts, followed by a short notice on authorship, license,
  redistribution and warranty.
- License: GPL-3.0-or-later with additional terms under section 7
  (`SUPPLEMENTAL-TERMS.txt`): the legal notices keep the attribution
  "Stud.App by Bodo Steffen" and the license notice, place and design are
  free. Modified versions are to be marked as such.
