//
// RGB+ColorScheme.swift
// StudIpUI / ColorScheme
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Hex, HSB and contrast-driven stepping for the scheme derivation.
//

import Foundation

extension RGB {
    /// From `0xRRGGBB`.
    init(hex: UInt32) {
        self.init(
            r: Double((hex >> 16) & 0xFF) / 255,
            g: Double((hex >> 8) & 0xFF) / 255,
            b: Double(hex & 0xFF) / 255
        )
    }

    /// As `0xRRGGBB`, rounded to 8 bits per channel.
    var hex: UInt32 {
        func byte(_ value: Double) -> UInt32 {
            UInt32((max(0, min(1, value)) * 255).rounded())
        }
        return byte(self.r) << 16 | byte(self.g) << 8 | byte(self.b)
    }

    /// The same colour after 8-bit rounding, so a check sees what is stored.
    var quantised: RGB {
        RGB(hex: self.hex)
    }

    /// Lowest contrast against any of `surfaces`.
    func minimumContrast(on surfaces: [RGB]) -> Double {
        surfaces.map { self.contrastRatio(against: $0) }.min() ?? 1
    }

    /// Moves toward `target` in 1 % steps until `goal` holds (or `target` is reached).
    func stepped(toward target: RGB, until goal: (RGB) -> Bool) -> RGB {
        for step in 0 ... 100 {
            let candidate = self.mixed(with: target, fraction: Double(step) / 100).quantised
            if goal(candidate) { return candidate }
        }
        return target
    }

    /// The lightest mix with white for which `condition` still holds.
    func lightest(where condition: (RGB) -> Bool) -> RGB {
        var best = self.quantised
        for step in 1 ... 100 {
            let candidate = self.mixed(with: .white, fraction: Double(step) / 100).quantised
            guard condition(candidate) else { break }
            best = candidate
        }
        return best
    }

    /// Hue in degrees, saturation and brightness in 0…1.
    var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let maximum = max(self.r, self.g, self.b)
        let minimum = min(self.r, self.g, self.b)
        let delta = maximum - minimum
        var hue = 0.0
        if delta > 0 {
            switch maximum {
            case self.r: hue = 60 * ((self.g - self.b) / delta).truncatingRemainder(dividingBy: 6)
            case self.g: hue = 60 * ((self.b - self.r) / delta + 2)
            default: hue = 60 * ((self.r - self.g) / delta + 4)
            }
        }
        return ((hue + 360).truncatingRemainder(dividingBy: 360), maximum == 0 ? 0 : delta / maximum, maximum)
    }

    /// From hue in degrees, saturation and brightness in 0…1.
    init(hue: Double, saturation: Double, brightness: Double) {
        let hue = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let chroma = brightness * saturation
        let secondary = chroma * (1 - abs((hue / 60).truncatingRemainder(dividingBy: 2) - 1))
        let offset = brightness - chroma
        let (red, green, blue): (Double, Double, Double) = switch Int(hue / 60) {
        case 0: (chroma, secondary, 0)
        case 1: (secondary, chroma, 0)
        case 2: (0, chroma, secondary)
        case 3: (0, secondary, chroma)
        case 4: (secondary, 0, chroma)
        default: (chroma, 0, secondary)
        }
        self.init(r: red + offset, g: green + offset, b: blue + offset)
    }
}
