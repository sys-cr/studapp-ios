# StudIpPlatform

**Deutsch** · [English](#english)

Was nur auf dem Gerät geht: das Anmelden mit AppAuth, die Keychain-Speicher für Tokens und den Kalender-Schlüssel, die Core-Data-Persistenz, die Einstellungen, der File-Provider, die Erinnerungen, Spotlight, die Hintergrund-Aktualisierung, der OpenMensa-Client und die Telemetrie, die aus bleibt, bis jemand zustimmt.

Erfüllt die Protokolle, die `StudIpCore` erklärt – ein Bildschirm hängt dadurch am Vertrag und nicht am Framework dahinter. Nichts hier protokolliert ein Geheimnis oder einen Nachrichtentext, und jeder Speicher gehört zu einem Standort, damit das Abmelden an einem keine Daten eines anderen zurücklässt.

**Hängt ab von** StudIpCore, AppAuth-iOS (auf 3.1.x festgelegt) · **Tests** `cd Packages/StudIpPlatform && swift test`

Die vollständige Paket- und Modulkarte und die Befehle zum Bauen und Testen stehen im
[Entwickler-Handbuch](../../docs/dev/README.md).

## English

What only works on the device: signing in with AppAuth, the Keychain stores for tokens and the calendar key, Core Data persistence, preferences, the file provider, reminders, Spotlight, background sync, the OpenMensa client and the telemetry that stays switched off until someone agrees.

Implements the protocols `StudIpCore` declares, so a screen depends on the contract and not on the framework behind it. Nothing here logs a secret or a message body, and every store is scoped per site so signing out of one cannot leave another's data behind.

**Depends on** StudIpCore, AppAuth-iOS (pinned to 3.1.x) · **Tests** `cd Packages/StudIpPlatform && swift test`

The whole package and module map, and how to build and test the app, is in the
[developer guide](../../docs/dev/README.md#english).
