//
//  AccessibilityMode.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Toggleable low-barrier mode.
//  Extends the WCAG 2.2 AA baseline with an app-internal
//  reinforcement.
//

import SwiftUI

/// App-level accessibility mode.
///
/// - `standard`: default behavior, WCAG 2.2 AA compatible.
/// - `lowBarrier`: reduced color palette, larger typography, less
///   animation, stronger borders, spacious density forced.
///   User-controllable via Settings.
public enum AccessibilityMode: String, Sendable, Codable, CaseIterable {
    case standard
    case lowBarrier

    /// Where the user's choice is stored, shared by the settings toggle and
    /// the app entry point that feeds it into the environment.
    public static let storageKey = "settings.accessibility_mode.v1"
}

/// Environment key for the app's AccessibilityMode.
public struct AccessibilityModeKey: EnvironmentKey {
    /// Defaults to the standard mode.
    public static let defaultValue: AccessibilityMode = .standard
}

public extension EnvironmentValues {
    /// User-selected accessibility mode for the app.
    /// Orthogonal to iOS system flags (Reduce Motion, Bold Text, ...).
    var studAppAccessibilityMode: AccessibilityMode {
        get { self[AccessibilityModeKey.self] }
        set { self[AccessibilityModeKey.self] = newValue }
    }

    /// Whether animation should be reduced.
    ///
    /// The system setting or the app's own low-barrier mode; either is enough.
    /// Views read this instead of `accessibilityReduceMotion`, because the
    /// system value cannot be overridden from inside the app.
    var studAppPrefersReducedMotion: Bool {
        self.accessibilityReduceMotion || self.studAppAccessibilityMode == .lowBarrier
    }

    /// Whether translucent surfaces should give way to opaque ones.
    ///
    /// Status must never rest on translucency alone; this is its opaque
    /// alternative, switched on by the system setting or by low-barrier mode.
    var studAppPrefersOpaqueSurfaces: Bool {
        self.accessibilityReduceTransparency || self.studAppAccessibilityMode == .lowBarrier
    }

    /// The contrast to resolve colours against.
    ///
    /// Low-barrier mode reads as increased contrast, so a user gets the
    /// stronger palette without having to change a system setting.
    var studAppEffectiveContrast: ColorSchemeContrast {
        self.studAppAccessibilityMode == .lowBarrier ? .increased : self.colorSchemeContrast
    }
}
