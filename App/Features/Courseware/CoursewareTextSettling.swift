//
//  CoursewareTextSettling.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Texts of a Courseware page render in web views that learn their height
//  only after loading. Shown at once, the page would grow under the finger
//  and a tap meant for one entry would hit the next. The reader therefore
//  keeps a page covered until the texts on screen have their height, for
//  a short while at most.
//

import Observation
import SwiftUI

/// The texts on screen that still wait for their height.
@MainActor
@Observable
final class CoursewareTextSettling {
    /// How long the page waits for texts to show up at all.
    static let grace: Duration = .milliseconds(120)
    /// The longest the page stays covered.
    static let limit: Duration = .milliseconds(1_500)

    /// Off in the snapshot tests, which capture a page at once.
    static var coversPages = true

    private(set) var isSettled = true
    private var waiting: Set<UUID> = []
    private var generation = 0
    private var graceOver = false

    /// Covers the page until its texts are laid out; call when a page shows.
    func settle() async {
        guard Self.coversPages else { return }
        self.generation += 1
        let generation = self.generation
        self.graceOver = false
        self.isSettled = false
        try? await Task.sleep(for: Self.grace)
        guard generation == self.generation else { return }
        self.graceOver = true
        self.update()
        try? await Task.sleep(for: Self.limit - Self.grace)
        guard generation == self.generation else { return }
        self.isSettled = true
    }

    /// A text on screen starts loading; returns its ticket for ``end(_:)``.
    func begin() -> UUID {
        let ticket = UUID()
        self.waiting.insert(ticket)
        return ticket
    }

    /// The text with `ticket` has its height, or left the screen.
    func end(_ ticket: UUID) {
        self.waiting.remove(ticket)
        self.update()
    }

    private func update() {
        if self.graceOver, self.waiting.isEmpty { self.isSettled = true }
    }
}

extension EnvironmentValues {
    /// The settling of the page the view belongs to; `nil` outside the reader.
    @Entry var coursewareTextSettling: CoursewareTextSettling?
}
