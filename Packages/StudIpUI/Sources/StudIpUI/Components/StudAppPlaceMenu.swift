//
// StudAppPlaceMenu.swift
// StudIpUI / Components
//
// A room name that, when the site knows where the room is, opens a menu:
// the map at the room's coordinates, the site's own room finder, or both.
// Without either it stays plain text.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI

/// Room name, as a menu when there is somewhere to go.
public struct StudAppPlaceMenu: View {
    private let name: String
    private let mapsURL: URL?
    private let finderURL: URL?
    private let mapsLabel: LocalizedStringKey
    private let finderLabel: LocalizedStringKey
    private let hint: LocalizedStringKey

    @Environment(\.openURL) private var openURL

    /// Creates the place.
    ///
    /// - Parameters:
    ///   - name: Room name.
    ///   - mapsURL: Map at the room's coordinates.
    ///   - finderURL: The site's room finder.
    ///   - mapsLabel: Menu entry for the map.
    ///   - finderLabel: Menu entry for the room finder.
    ///   - hint: What the menu offers, for VoiceOver.
    public init(
        name: String,
        mapsURL: URL?,
        finderURL: URL?,
        mapsLabel: LocalizedStringKey,
        finderLabel: LocalizedStringKey,
        hint: LocalizedStringKey
    ) {
        self.name = name
        self.mapsURL = mapsURL
        self.finderURL = finderURL
        self.mapsLabel = mapsLabel
        self.finderLabel = finderLabel
        self.hint = hint
    }

    public var body: some View {
        if self.mapsURL == nil, self.finderURL == nil {
            Text(verbatim: self.name)
        } else {
            Menu {
                if let mapsURL {
                    Button { self.openURL(mapsURL) } label: { Label(self.mapsLabel, systemImage: "map") }
                }
                if let finderURL {
                    Button { self.openURL(finderURL) } label: {
                        Label(self.finderLabel, systemImage: "arrow.up.right.square")
                    }
                }
            } label: {
                Text(verbatim: self.name)
                    .underline()
                    .multilineTextAlignment(.leading)
                    // Primary, not the accent: the room also sits on a course
                    // tint, and the accent shade is measured against its own
                    // wash. The underline carries the affordance.
                    .foregroundStyle(.primary)
                    .frame(minHeight: HitTarget.minimum, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityHint(self.hint)
        }
    }
}
