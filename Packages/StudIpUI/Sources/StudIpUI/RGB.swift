//
// RGB.swift
// StudIpUI
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI

// MARK: - RGB helper (internal)

/// Internal RGB helper for color manipulations that SwiftUI's `Color`
/// does not expose directly.
///
/// SwiftUI does not expose a color's RGB components cross-platform
/// (UIColor / NSColor do, but would force `#if os(iOS)` /
/// `#if os(macOS)` branching). We solve this with this slim wrapper,
/// used only where hex strings are decomposed or colors are derived
/// arithmetically – primarily in the colour-scheme derivation.
///
/// Visibility: `internal` (tests reach in via `@testable import`).
struct RGB: Equatable {
    let r: Double
    let g: Double
    let b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// Parses a hex string of the form `#RRGGBB` or `RRGGBB`.
    /// Returns `nil` on invalid input – no force unwrap.
    init?(hexString: String) {
        var hex = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let intVal = UInt32(hex, radix: 16) else {
            return nil
        }
        self.init(
            r: Double((intVal >> 16) & 0xFF) / 255.0,
            g: Double((intVal >> 8) & 0xFF) / 255.0,
            b: Double(intVal & 0xFF) / 255.0
        )
    }

    /// Linear mix with `target` in RGB space.
    /// `fraction` is clamped to `[0, 1]` – `0.0` = unchanged, `1.0` = `target`.
    func mixed(with target: RGB, fraction: Double) -> RGB {
        let f = max(0.0, min(1.0, fraction))
        return RGB(
            r: self.r + (target.r - self.r) * f,
            g: self.g + (target.g - self.g) * f,
            b: self.b + (target.b - self.b) * f
        )
    }

    /// Mix with white – lighten. `amount = 0.0` = unchanged, `1.0` = pure white.
    func lightened(by amount: Double) -> RGB {
        self.mixed(with: .white, fraction: amount)
    }

    /// Mix with black – darken. `amount = 0.0` = unchanged, `1.0` = pure black.
    func darkened(by amount: Double) -> RGB {
        self.mixed(with: .black, fraction: amount)
    }

    static let white = RGB(r: 1.0, g: 1.0, b: 1.0)
    static let black = RGB(r: 0.0, g: 0.0, b: 0.0)

    /// SwiftUI Color for UI use.
    var color: Color {
        Color(red: self.r, green: self.g, blue: self.b)
    }

    // MARK: - WCAG 2.2 contrast

    /// Relative luminance per WCAG 2.2 §3.1.3 (the gamma-corrected
    /// formula used by `text.contrastRatio(...)`). Range `[0, 1]`,
    /// 0 = absolute black, 1 = absolute white.
    var relativeLuminance: Double {
        let r = Self.linearizeChannel(self.r)
        let g = Self.linearizeChannel(self.g)
        let b = Self.linearizeChannel(self.b)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// WCAG 2.2 contrast ratio between two surfaces. Always returns
    /// a value ≥ 1 (the lighter surface is the divisor).
    func contrastRatio(against other: RGB) -> Double {
        let l1 = self.relativeLuminance
        let l2 = other.relativeLuminance
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// WCAG sRGB→linear conversion. Reverses the gamma curve so
    /// `relativeLuminance` ends up in linear-RGB space, which is what
    /// the human-vision contrast formula expects.
    private static func linearizeChannel(_ channel: Double) -> Double {
        channel <= 0.03928
            ? channel / 12.92
            : pow((channel + 0.055) / 1.055, 2.4)
    }
}

// MARK: - Color helpers

public extension Color {
    /// Parses a hex string of the form `#RRGGBB` or `RRGGBB`.
    /// Returns `nil` on invalid input (instead of force unwrap).
    init?(hexString: String) {
        guard let rgb = RGB(hexString: hexString) else { return nil }
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b)
    }
}
