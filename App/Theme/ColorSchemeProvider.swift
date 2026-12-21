//
//  ColorSchemeProvider.swift
//  App / Theme
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Chooses the active colour scheme and hands it to the token layer.
//  The school's scheme (from the directory record) is the default when
//  one is delivered; otherwise Aurora. The user's choice wins while it
//  still exists and survives logout – it is an app preference, not
//  tenant data.
//

import Foundation
import Observation
import StudIpCore
import StudIpUI

/// App-wide holder of the colour-scheme choice.
@MainActor
@Observable
public final class ColorSchemeProvider {
    /// UserDefaults key of the chosen scheme id.
    public static let selectionKey = "settings.color_theme.v1"

    /// The school's scheme, when the directory record carries a valid accent.
    public private(set) var location: StudAppColorScheme?
    /// Id of the user's choice; `nil` = default.
    public private(set) var selectedID: String?
    /// Whether low-barrier mode asks for the increased-contrast variants.
    public private(set) var increasedContrast = false
    /// Counts scheme changes. SwiftUI redraws a view only when its inputs
    /// change, so views that keep their own state would keep the old colours;
    /// the tab shell uses this as the content identity to redraw everything.
    public private(set) var revision = 0

    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.selectedID = defaults.string(forKey: Self.selectionKey)
        self.activate()
    }

    /// The scheme in use.
    public var active: StudAppColorScheme {
        StudAppColorScheme.resolve(selectedID: self.selectedID, location: self.location)
    }

    /// Schemes in picker order.
    public var choices: [StudAppColorScheme] {
        StudAppColorScheme.choices(location: self.location)
    }

    /// Takes the school's scheme from the organisation record.
    public func apply(from organization: Organization) {
        self.location = StudAppColorScheme.location(accentHex: organization.accentColorHex)
        self.activate()
    }

    /// Stores the user's choice.
    public func select(_ id: String) {
        self.selectedID = id
        self.defaults.set(id, forKey: Self.selectionKey)
        self.activate()
    }

    /// Switches the increased-contrast variants for low-barrier mode.
    public func setIncreasedContrast(_ enabled: Bool) {
        guard enabled != self.increasedContrast else { return }
        self.increasedContrast = enabled
        self.activate()
    }

    /// Drops the school's scheme after logout; the choice stays.
    public func reset() {
        self.location = nil
        self.activate()
    }

    private func activate() {
        self.revision += 1
        StudAppActiveColorScheme.apply(self.active, increasedContrast: self.increasedContrast)
    }
}
