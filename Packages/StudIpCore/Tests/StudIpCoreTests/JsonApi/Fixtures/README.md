# Fixtures

**Deutsch** · [English](#english)

JSON:API-Antworten einer lokalen Stud.IP-Testinstanz als Basis für Unit-Tests. Personen, Veranstaltungen und Kennungen sind erfunden.

## Pflege

Fixtures werden **nicht** automatisch aktualisiert. Neue oder geänderte
Responses werden von einer lokalen Stud.IP-Instanz (Stud.IP 6.2, im Beispiel
auf Port 8062) abgerufen und deterministisch mit `jq --sort-keys` hier abgelegt,
zum Beispiel:

```bash
curl -s -u test_autor:testing -H 'Accept: application/vnd.api+json' \
  http://localhost:8062/jsonapi.php/v1/blubber-threads | jq --sort-keys . > blubber-threads-collection.json
```

## Struktur

Benennung nach Ressource und Szenario:

- `news-*.json` – `GET /studip/news`, `GET /courses/{id}/news`
- `blubber-*.json` – `GET /blubber-threads`, `GET /blubber-threads/{id}/comments`
- `courseware-*.json` – `GET /courses/{id}/courseware-units`,
  `GET /courseware-structural-elements/{id}`, `GET /file-refs/{id}`
- `activitystream-page.json` – `GET /users/{id}/activitystream`, erste Seite
  (`page[limit]=2`) mit `links.next`
- `activitystream-mixed.json` – von Hand nach dem Stud.IP-6.2-Schema
  (`JsonApi/Schemas/Activity.php`) gebaut, weil die lokale Instanz nur
  Datei- und Courseware-Aktivitäten liefert: Kurs-, Nutzer- und
  Einrichtungskontext, eine eigene Aktion, ein Eintrag ohne `mkdate`
- `forum-discussions.json`, `forum-postings.json`, `forum-posting-created.json` –
  Forum ab Stud.IP 6.1, nach echten Antworten einer 6.3 mit ersetzten
  Kennungen und Namen. Von Hand ergänzt: eine geschlossene, angeheftete
  Diskussion und zwei anonyme Beiträge, einer davon der eigene (den eigenen
  Namen liefert der Server auch dann mit)

## Aktualisierung bei Schema-Drift

Wenn Stud.IP in einer neuen Minor-Version ein Feld umbenennt oder entfernt:

1. Betroffene Responses neu abrufen
2. Diff der Fixture-JSON-Dateien prüfen
3. Dekoder-Code entsprechend anpassen
4. Im Changelog vermerken, wenn die Änderung in der App sichtbar ist

## English

JSON:API responses of a local Stud.IP test instance as the basis for unit tests. People, courses and ids are made up.

### Maintenance

Fixtures are **not** updated automatically. New or changed responses are
fetched from a local Stud.IP instance (Stud.IP 6.2, on port 8062 in the
example) and stored here deterministically with `jq --sort-keys`, for
example:

```bash
curl -s -u test_autor:testing -H 'Accept: application/vnd.api+json' \
  http://localhost:8062/jsonapi.php/v1/blubber-threads | jq --sort-keys . > blubber-threads-collection.json
```

### Structure

Named by resource and scenario:

- `news-*.json` – `GET /studip/news`, `GET /courses/{id}/news`
- `blubber-*.json` – `GET /blubber-threads`, `GET /blubber-threads/{id}/comments`
- `courseware-*.json` – `GET /courses/{id}/courseware-units`,
  `GET /courseware-structural-elements/{id}`, `GET /file-refs/{id}`
- `activitystream-page.json` – `GET /users/{id}/activitystream`, first page
  (`page[limit]=2`) with `links.next`
- `activitystream-mixed.json` – built by hand following the Stud.IP 6.2 schema
  (`JsonApi/Schemas/Activity.php`), because the local instance only delivers
  file and Courseware activities: course, user and institute context, an own
  action, an entry without `mkdate`
- `forum-discussions.json`, `forum-postings.json`, `forum-posting-created.json` –
  the forum since Stud.IP 6.1, from real 6.3 responses with ids and names
  replaced. Added by hand: a closed, pinned discussion and two anonymous
  postings, one of them the user's own (the server sends the user's own name
  even then)

### Updating on schema drift

When Stud.IP renames or removes a field in a new minor version:

1. Fetch the affected responses again
2. Review the diff of the fixture JSON files
3. Adjust the decoder code accordingly
4. Record it in the changelog when the change is visible in the app
