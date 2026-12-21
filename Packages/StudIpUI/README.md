# StudIpUI

**Deutsch** · [English](#english)

Das Design-System: die SwiftUI-Bausteine, aus denen jeder Bildschirm besteht, die Farbschemata, die Schrift Lato und die Design-Tokens in `DesignTokens.swift` – Abstände, Radien, Farben, Typografie – dazu die Regeln für Barrierefreiheit und den barrierearmen Modus.

Die Bausteine wissen nichts von Stud.IP: Sie bekommen, was sie zeigen, als Parameter und laden es nie selbst. Ein Baustein, den genau ein Bildschirm benutzt, bleibt bei diesem Bildschirm, bis ein zweiter ihn will.

**Hängt ab von** StudIpCore · **Tests** `cd Packages/StudIpUI && swift test`

Die vollständige Paket- und Modulkarte und die Befehle zum Bauen und Testen stehen im
[Entwickler-Handbuch](../../docs/dev/README.md).

## English

The design system: the SwiftUI components every screen is built from, the colour schemes, the Lato typeface and the design tokens in `DesignTokens.swift` (spacing, radii, colours, type) plus the accessibility and low-barrier rules.

Components know nothing about Stud.IP: they take what they show as parameters and never load it. A component used by exactly one screen stays next to that screen until a second one wants it.

**Depends on** StudIpCore · **Tests** `cd Packages/StudIpUI && swift test`

The whole package and module map, and how to build and test the app, is in the
[developer guide](../../docs/dev/README.md#english).
