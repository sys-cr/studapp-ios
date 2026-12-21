//
// StudAppActiveColorScheme.swift
// StudIpUI / ColorScheme
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The scheme the colour tokens resolve against. Tokens are read in well over
// a hundred places, most of them outside any SwiftUI state, so they resolve
// the scheme when they are drawn. A switch bumps a trait on every window
// scene; UIKit then re-resolves every dynamic colour, as it does for dark
// mode, and nothing loses its navigation state.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Holds the active colour scheme for the token lookups in ``StudAppColor``.
public enum StudAppActiveColorScheme {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var scheme = StudAppColorScheme.aurora
        var increasedContrast = false
        var revision = 0
    }

    private static let box = Box()

    /// The scheme the tokens currently resolve against.
    public static var current: StudAppColorScheme {
        self.box.lock.withLock { self.box.scheme }
    }

    /// Whether the app asks for more contrast than the system does (low-barrier mode).
    static var increasedContrast: Bool {
        self.box.lock.withLock { self.box.increasedContrast }
    }

    /// Makes `scheme` active and redraws every token that depends on it.
    ///
    /// - Parameters:
    ///   - scheme: the colour scheme that becomes the active one.
    ///   - increasedContrast: the app's own request for more contrast
    ///     (low-barrier mode), on top of the system's "Increase Contrast".
    @MainActor
    public static func apply(_ scheme: StudAppColorScheme, increasedContrast: Bool) {
        let revision: Int = self.box.lock.withLock {
            self.box.scheme = scheme
            self.box.increasedContrast = increasedContrast
            self.box.revision += 1
            return self.box.revision
        }
        #if canImport(UIKit)
            for case let windowScene as UIWindowScene in UIApplication.shared.connectedScenes {
                windowScene.traitOverrides[StudAppColorSchemeTrait.self] = revision
            }
        #endif
    }

    /// Accent roles a token can resolve to.
    enum Role {
        case fill, text, strong, soft
    }

    /// A colour that follows the active scheme, the appearance and the
    /// contrast setting at the moment it is drawn.
    static func color(_ role: Role) -> Color {
        self.dynamic { scheme, dark, high in scheme.tone(for: role).value(dark: dark, highContrast: high) }
    }

    /// A dynamic colour from any value of the active scheme.
    static func dynamic(_ value: @escaping @Sendable (StudAppColorScheme, _ dark: Bool, _ high: Bool) -> UInt32)
        -> Color {
        #if canImport(UIKit)
            Color(uiColor: UIColor { traits in
                // Reading the trait ties the colour to scheme switches.
                _ = traits[StudAppColorSchemeTrait.self]
                let dark = traits.userInterfaceStyle == .dark
                let high = traits.accessibilityContrast == .high || Self.increasedContrast
                return UIColor(rgb: RGB(hex: value(Self.current, dark, high)))
            })
        #else
            Color(hex: value(self.current, false, self.increasedContrast))
        #endif
    }
}

#if canImport(UIKit)
    /// Revision of the active scheme; changing it re-resolves the dynamic colours.
    struct StudAppColorSchemeTrait: UITraitDefinition {
        static let defaultValue = 0
    }
#endif

extension StudAppColorScheme {
    func tone(for role: StudAppActiveColorScheme.Role) -> Tone {
        switch role {
        case .fill: self.fill
        case .text: self.text
        case .strong: self.strong
        case .soft: self.soft
        }
    }
}

extension Color {
    /// A fixed colour from an RGB value.
    init(rgb: RGB) {
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    /// A fixed colour from `0xRRGGBB`.
    init(hex: UInt32) {
        self.init(rgb: RGB(hex: hex))
    }
}

#if canImport(UIKit)
    extension UIColor {
        convenience init(rgb: RGB) {
            self.init(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
        }
    }
#endif
