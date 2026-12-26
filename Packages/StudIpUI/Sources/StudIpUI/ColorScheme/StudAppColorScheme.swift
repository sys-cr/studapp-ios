//
// StudAppColorScheme.swift
// StudIpUI / ColorScheme
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// A colour scheme bundles the accent in every role the UI uses it in, the
// band for rims and bars, and nine course tones. The built-in schemes and a
// school's own scheme share one derivation, so every scheme meets the same
// contrast rules (checked in `StudAppColorSchemeTests`).
//

import Foundation
import SwiftUI

/// A colour scheme of the app.
public struct StudAppColorScheme: Sendable, Equatable, Identifiable {
    /// One colour role in light and dark appearance, each with a variant
    /// for "Increase Contrast". Values are RGB hex (`0xRRGGBB`).
    public struct Tone: Sendable, Equatable {
        public let light: UInt32
        public let dark: UInt32
        public let lightHigh: UInt32
        public let darkHigh: UInt32

        /// Creates a tone; the high-contrast variants default to the regular ones.
        public init(light: UInt32, dark: UInt32, lightHigh: UInt32? = nil, darkHigh: UInt32? = nil) {
            self.light = light
            self.dark = dark
            self.lightHigh = lightHigh ?? light
            self.darkHigh = darkHigh ?? dark
        }

        /// The value for an appearance.
        public func value(dark: Bool, highContrast: Bool) -> UInt32 {
            switch (dark, highContrast) {
            case (true, true): self.darkHigh
            case (true, false): self.dark
            case (false, true): self.lightHigh
            case (false, false): self.light
            }
        }
    }

    /// Stable identifier, persisted as the user's choice.
    public let id: String
    /// Filled controls and badges; carries white text (≥ 4.5:1, ≥ 7:1 with
    /// increased contrast).
    public let fill: Tone
    /// Accent text, glyphs and indicators on page and card surfaces (≥ 4.5:1).
    public let text: Tone
    /// Pressed states and emphasis.
    public let strong: Tone
    /// Pale tint behind accent glyphs; `text` stays ≥ 4.5:1 on it.
    public let soft: Tone
    /// Band for rims, bars and decorative washes – never behind body text.
    public let band: [UInt32]
    /// Nine course tones, indexed by the Stud.IP colour group (0–8).
    public let palette: [UInt32]

    /// Creates a scheme from explicit tones.
    public init(id: String, fill: Tone, text: Tone, strong: Tone, soft: Tone, band: [UInt32], palette: [UInt32]) {
        self.id = id
        self.fill = fill
        self.text = text
        self.strong = strong
        self.soft = soft
        self.band = band
        self.palette = palette
    }

    // MARK: - Course tones

    /// Tone for a Stud.IP colour group, `nil` for anything outside 0–8.
    public func courseTone(_ group: Int?) -> UInt32? {
        guard let group, self.palette.indices.contains(group) else { return nil }
        return self.palette[group]
    }

    /// Whether text on a tone reads better in black than in white.
    public static func prefersDarkText(on tone: UInt32) -> Bool {
        let luminance = RGB(hex: tone).relativeLuminance
        return (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)
    }
}

// MARK: - Choosing the active scheme

public extension StudAppColorScheme {
    /// Id of the school's own scheme in a user's selection.
    static let locationID = "location"

    /// The scheme to show: the user's choice if it still exists, otherwise the
    /// school's scheme when one is delivered, otherwise Aurora.
    static func resolve(selectedID: String?, location: StudAppColorScheme?) -> StudAppColorScheme {
        if let selectedID {
            if selectedID == self.locationID, let location { return location }
            if let builtIn = Self.builtIn.first(where: { $0.id == selectedID }) { return builtIn }
        }
        return location ?? .aurora
    }

    /// Schemes in picker order: Aurora first, the school's next when delivered.
    static func choices(location: StudAppColorScheme?) -> [StudAppColorScheme] {
        [aurora] + (location.map { [$0] } ?? []) + builtIn.filter { $0.id != aurora.id }
    }
}

// MARK: - Derivation

public extension StudAppColorScheme {
    /// Builds a scheme from two accent seeds so every role meets the
    /// contrast rules: text ≥ 4.5:1 on page and card surfaces, ≥ 7:1 for
    /// "Increase Contrast", white on the fill ≥ 4.5:1, text on its soft tint
    /// ≥ 4.5:1.
    static func derived(
        id: String,
        accentLight: UInt32,
        accentDark: UInt32,
        band: [UInt32],
        palette: [UInt32]
    ) -> StudAppColorScheme {
        let textLight = RGB(hex: accentLight).stepped(toward: .black) { $0.minimumContrast(on: Surface.light) >= 4.5 }
        let textDark = RGB(hex: accentDark).stepped(toward: .white) { $0.minimumContrast(on: Surface.dark) >= 4.5 }
        let fillDark = textLight.lightest { $0.contrastRatio(against: .white) >= 4.5 }
        let highLight = textLight.stepped(toward: .black) { $0.minimumContrast(on: Surface.light) >= 7 }
        let highDark = textDark.stepped(toward: .white) { $0.minimumContrast(on: Surface.dark) >= 7 }
        let softLight = Self.tint(of: textLight, over: .white, alphas: [0.12, 0.10, 0.08, 0.06], readableBy: textLight)
        let softDark = Self.tint(
            of: fillDark,
            over: Surface.page,
            alphas: [0.18, 0.14, 0.10, 0.06],
            readableBy: textDark
        )
        return StudAppColorScheme(
            id: id,
            fill: Tone(light: textLight.hex, dark: fillDark.hex, lightHigh: highLight.hex, darkHigh: highLight.hex),
            text: Tone(light: textLight.hex, dark: textDark.hex, lightHigh: highLight.hex, darkHigh: highDark.hex),
            strong: Tone(light: textLight.darkened(by: 0.2).hex, dark: textDark.hex),
            soft: Tone(light: softLight.hex, dark: softDark.hex),
            band: Self.readableBand(band),
            palette: palette
        )
    }

    /// Moves band stops just far enough that text on the Aurora washes
    /// (header, sheet top, edit bar) stays ≥ 4.5:1: dark stops
    /// lighten for secondary text in light mode, bright stops darken for
    /// white text in dark mode. Stops that already pass stay untouched.
    static func readableBand(_ band: [UInt32]) -> [UInt32] {
        band.map { hex in
            RGB(hex: hex)
                .stepped(toward: .white) { Self.readsOnWash($0, dark: false) }
                .stepped(toward: .black) { Self.readsOnWash($0, dark: true) }
                .hex
        }
    }

    /// Whether every text colour on every wash of `stop` meets 4.5:1
    /// (4.6 leaves room for 8-bit rounding in the renderer).
    private static func readsOnWash(_ stop: RGB, dark: Bool) -> Bool {
        let base = dark ? Surface.page : .white
        let primary: RGB = dark ? .white : .black
        let secondary = dark ? Surface.secondaryTextDark : Surface.secondaryTextLight
        let washes: [(Double, [RGB])] = [
            (StudAppAuroraWash.editBar, [primary]),
            (StudAppAuroraWash.sheetTop, [primary, secondary])
        ]
        return washes.allSatisfy { opacity, texts in
            let wash = base.mixed(with: stop, fraction: opacity).quantised
            return texts.allSatisfy { $0.contrastRatio(against: wash) >= 4.6 }
        }
    }

    /// A school's scheme from its accent colour (`#RRGGBB`). The band and the
    /// course tones are derived from the accent until the school delivers its
    /// own. `nil` when the value is not a colour.
    static func location(accentHex: String?) -> StudAppColorScheme? {
        guard let accentHex, let base = RGB(hexString: accentHex) else { return nil }
        let dark = base.stepped(toward: .white) { $0.minimumContrast(on: Surface.dark) >= 4.5 }
        return .derived(
            id: Self.locationID,
            accentLight: base.hex,
            accentDark: dark.hex,
            band: [base.darkened(by: 0.35).hex, base.hex, base.lightened(by: 0.55).hex],
            palette: Self.tones(around: base)
        )
    }

    /// Below this saturation a colour reads as grey.
    private static let neutralSaturation = 0.1

    /// Nine tones in the family of `base`: neighbouring hues at varied depth.
    /// Black, white and grey have no hue to vary; they take the tones of
    /// ``graphite``.
    internal static func tones(around base: RGB) -> [UInt32] {
        let (hue, saturation, brightness) = base.hsb
        guard saturation >= self.neutralSaturation else { return self.graphite.palette }
        let steps: [(Double, Double, Double)] = [
            (0, 1, 1), (-14, 0.9, 1.1), (14, 0.9, 0.85), (-26, 0.75, 0.95), (26, 0.8, 1.05),
            (0, 0.6, 0.7), (-8, 1, 0.75), (8, 0.55, 1.15), (0, 0.4, 1.2)
        ]
        return steps.map { offset, saturationScale, brightnessScale in
            RGB(
                hue: hue + offset,
                saturation: min(1, saturation * saturationScale),
                brightness: min(1, max(0.25, brightness * brightnessScale))
            ).hex
        }
    }

    /// The strongest tint of `colour` over `base` on which `text` stays ≥ 4.5:1.
    private static func tint(of colour: RGB, over base: RGB, alphas: [Double], readableBy foreground: RGB) -> RGB {
        for alpha in alphas {
            let candidate = base.mixed(with: colour, fraction: alpha).quantised
            if foreground.contrastRatio(against: candidate) >= 4.5 { return candidate }
        }
        return base
    }
}

// MARK: - Surfaces the rules are checked against

/// Page and card surfaces (mirrors the `Background` and `BackgroundSecondary` assets).
enum Surface {
    static let light = [RGB(hex: 0xFFFFFF), RGB(hex: 0xF2F2F7)]
    static let dark = [RGB(hex: 0x0F1217), RGB(hex: 0x1B2129)]
    static let page = RGB(hex: 0x0F1217)
    /// `TextSecondary` in light and dark appearance.
    static let secondaryTextLight = RGB(hex: 0x595966)
    static let secondaryTextDark = RGB(hex: 0xB0B4BE)
}
