//
//  AppColorSchemeOverride.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  App-specific light/dark override. Users can choose in Settings
//  whether the app follows the system or overrides the system
//  setting for this app only.
//
//  Storage:
//    - UserDefaults key `settings.color_scheme.v1` as a string raw value
//    - `@AppStorage`-compatible; RootView applies the override via
//      `.preferredColorScheme(_:)` to the whole view tree, which
//      covers all tab roots, sheets and push-detail views.
//

import SwiftUI

/// How the app-specific color scheme override is set.
public enum AppColorSchemeOverride: String, CaseIterable, Sendable {
    /// Follows the system (default – no override).
    case system
    /// Force light, independent of the system.
    case light
    /// Force dark, independent of the system.
    case dark

    /// UserDefaults key – versioned for future schema changes.
    public static let storageKey = "settings.color_scheme.v1"

    /// Value for the `.preferredColorScheme(_:)` modifier. `nil` =
    /// SwiftUI asks the system.
    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// Localized display text for the settings picker.
    public var displayKey: LocalizedStringKey {
        switch self {
        case .system: "feat.settings.appearance.system"
        case .light: "feat.settings.appearance.light"
        case .dark: "feat.settings.appearance.dark"
        }
    }

    /// SF Symbol for the picker display.
    public var systemImage: String {
        switch self {
        case .system: "circle.righthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.fill"
        }
    }
}
