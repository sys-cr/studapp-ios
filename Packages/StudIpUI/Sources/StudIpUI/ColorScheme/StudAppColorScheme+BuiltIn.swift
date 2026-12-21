//
// StudAppColorScheme+BuiltIn.swift
// StudIpUI / ColorScheme
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The built-in schemes: Aurora, the classic Stud.IP blue, a neutral one, and a classic palette
// anchored on each Aurora colour, plus two more to keep the picker even.
// Names and descriptions are localised by the app (`feat.settings.color_scheme.<id>…`).
//

import Foundation

public extension StudAppColorScheme {
    /// All built-in schemes in picker order.
    static let builtIn: [StudAppColorScheme] = [
        .aurora, .studip, .graphite, .lagoon, .glacier, .forest, .night, .sunset, .sunrise, .bonbon
    ]

    /// The Stud.App band. Accent roles are the long-standing Campus Indigo tokens.
    static let aurora = StudAppColorScheme(
        id: "aurora",
        fill: Tone(light: 0x5D3DC0, dark: 0x7D5EE8, lightHigh: 0x4928A3, darkHigh: 0x4928A3),
        text: Tone(light: 0x5D3DC0, dark: 0x9F84FF, lightHigh: 0x4928A3, darkHigh: 0xC6B8FA),
        strong: Tone(light: 0x4928A3, dark: 0x9F84FF),
        soft: Tone(light: 0xEFEBFB, dark: 0x1E1735),
        band: [0x2ECDBE, 0x2ECC71, 0x5D3DC0, 0xE91E63, 0xF5B041],
        palette: [0x5D3DC0, 0xE91E63, 0x2ECDBE, 0x2ECC71, 0xF5B041, 0xE74C3C, 0x2980B9, 0x9B3FA8, 0x16A085]
    )

    /// The classic Stud.IP blue (`#28497C`), as the web interface wears it.
    static let studip = derived(
        id: "studip", accentLight: 0x28497C, accentDark: 0x8FB2E6,
        band: [0x1B3560, 0x28497C, 0x7C9FCF],
        palette: [0x28497C, 0x1F6FB5, 0x5C7FB0, 0x3B6EA5, 0x1B3560, 0x7C9FCF, 0x2E7D9A, 0x4A5F8A, 0xA1AEC7]
    )

    /// Quiet and neutral.
    static let graphite = derived(
        id: "graphite", accentLight: 0x3F4652, accentDark: 0xC3C9D4,
        band: [0x2B3038, 0x6B7280, 0xC3C9D4],
        palette: [0x4A5260, 0x6B7280, 0x374151, 0x8A94A6, 0x556070, 0x2F3A48, 0x7D8796, 0x5E6B7C, 0x9AA3B2]
    )

    /// Sea and coast, from the Aurora turquoise.
    static let lagoon = derived(
        id: "lagoon", accentLight: 0x0B6E69, accentDark: 0x36E0CF,
        band: [0x0B4F5E, 0x2ECDBE, 0xA8EDE6],
        palette: [0x0B6E69, 0x1993A6, 0x2A6F97, 0x3FA7A0, 0x0D4C5E, 0x5BA4C4, 0x1B8C6E, 0x264E86, 0x7CC6BE]
    )

    /// Moss and leaf green, from the Aurora green.
    static let forest = derived(
        id: "forest", accentLight: 0x2D6A4F, accentDark: 0x74D39A,
        band: [0x1B4332, 0x2ECC71, 0xB7E4C7],
        palette: [0x2D6A4F, 0x40916C, 0x52734D, 0x1B4332, 0x74A57F, 0x6B8E23, 0x3A5A40, 0x588157, 0x95B46A]
    )

    /// Night blue and violet, from the Aurora indigo.
    static let night = derived(
        id: "night", accentLight: 0x3B2F80, accentDark: 0xA99BFF,
        band: [0x141A45, 0x5D3DC0, 0xB9A8FF],
        palette: [0x3B2F80, 0x5D3DC0, 0x2E4A8C, 0x6B5CA5, 0x1B1F5E, 0x483D8B, 0x7A6FB8, 0x232C54, 0x8E9AC9]
    )

    /// Magenta, rosé and orange, from the Aurora pink.
    static let sunset = derived(
        id: "sunset", accentLight: 0xA4167A, accentDark: 0xFF8FA3,
        band: [0x5A189A, 0xE91E63, 0xF29E4C],
        palette: [0xA4167A, 0xE91E63, 0xC2185B, 0xE4572E, 0x7B1FA2, 0xD84A6B, 0xF29E4C, 0x9C2767, 0xB5476C]
    )

    /// Red, orange and yellow, from the Aurora yellow-orange.
    static let sunrise = derived(
        id: "sunrise", accentLight: 0xB93A0A, accentDark: 0xFFB347,
        band: [0xC1121F, 0xF3722C, 0xF8961E, 0xFFD166],
        palette: [0xC1121F, 0xE63946, 0xF3722C, 0xF8961E, 0xFFB703, 0xE85D04, 0xD62828, 0xF9844A, 0xFFD166]
    )

    /// Pink in every shade.
    static let bonbon = derived(
        id: "bonbon", accentLight: 0xB8048C, accentDark: 0xF29AD8,
        band: [0xF7B8E4, 0xF039B1, 0xE305AD],
        palette: [0xF29AD8, 0xEE71C3, 0xF658B8, 0xF039B1, 0xE305AD, 0xC70494, 0xF7B8E4, 0xD93DA0, 0xA8037D]
    )

    /// Ice blue, cyan and mint.
    static let glacier = derived(
        id: "glacier", accentLight: 0x0369A1, accentDark: 0x7DD3FC,
        band: [0x0369A1, 0x22D3EE, 0xA7F3D0],
        palette: [0x0369A1, 0x0EA5E9, 0x38BDF8, 0x22D3EE, 0x14B8A6, 0x34D399, 0x0284C7, 0x7DD3FC, 0xA7F3D0]
    )
}
