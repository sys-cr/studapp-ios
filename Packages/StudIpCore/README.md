# StudIpCore

**Deutsch** · [English](#english)

Die Domäne und alles, was sich ohne Gerät entscheiden lässt: die Stud.IP-Typen, das Decoding der JSON:API, die Standort-Discovery und der `app-connect`-Vertrag, die Regeln von Blubber, Courseware, Dateien, Orten und Mensa, das Säubern von allem, was von einem Server kam, und der DSGVO-Export (`Privacy/DSGVODataExporter.swift`).

Reines Swift. Kein SwiftUI, kein UIKit, keine `UserDefaults`, kein Keychain – einen Wert von der Plattform reicht der Aufrufer herein. Deshalb sind die Regeln hier ohne Simulator prüfbar. Protokolle stehen hier, ihre Implementierungen in `StudIpPlatform`.

**Hängt ab von** nichts · **Tests** `cd Packages/StudIpCore && swift test`

Die vollständige Paket- und Modulkarte und die Befehle zum Bauen und Testen stehen im
[Entwickler-Handbuch](../../docs/dev/README.md).

## English

The domain and everything that can be decided without a device: the Stud.IP types, the JSON:API decoding, the site discovery and the `app-connect` contract, the rules of Blubber, Courseware, files, places and the canteen, the sanitisation of anything that came from a server, and the GDPR export (`Privacy/DSGVODataExporter.swift`).

Pure Swift. No SwiftUI, no UIKit, no `UserDefaults`, no Keychain. A value that comes from the platform is handed in by the caller, which is why the rules here are testable without a simulator. Protocols live here; their implementations live in `StudIpPlatform`.

**Depends on** nothing · **Tests** `cd Packages/StudIpCore && swift test`

The whole package and module map, and how to build and test the app, is in the
[developer guide](../../docs/dev/README.md#english).
