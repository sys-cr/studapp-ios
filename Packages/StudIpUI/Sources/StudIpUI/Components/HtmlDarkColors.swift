//
//  HtmlDarkColors.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Stud.IP has no dark mode, so authors pick colours for a white page:
//  dark blue headings, pale table cells. On the app's dark background
//  these would be unreadable, so in dark mode the inline `color` and
//  `background-color` values of sanitized HTML are turned around – the
//  hue stays, the lightness flips – until text reaches 4.5:1 against the
//  page and a background reaches 4.5:1 against the light body text.
//  Colours that already work are left alone.
//
//  Works on canonical sanitizer output: every attribute value is
//  double-quoted and contains no raw `"`.
//

import Foundation
import SwiftUI

/// Adapts the inline colours of sanitized HTML to a dark page.
enum HtmlDarkColors {
    /// Background of the page the HTML is shown on.
    static let page = RGB(r: 0.11, g: 0.11, b: 0.12)
    /// Default text colour on that page.
    static let text = RGB.white
    /// Contrast both kinds of colour must reach.
    static let minimumContrast = 4.5

    /// `html` with its inline text and background colours readable on ``page``.
    static func adapted(_ html: String) -> String {
        guard html.contains("style=\"") else { return html }
        var output = ""
        var rest = Substring(html)
        while let start = rest.range(of: "style=\"") {
            output += rest[..<start.upperBound]
            guard let end = rest[start.upperBound...].firstIndex(of: "\"") else {
                rest = rest[start.upperBound...]
                break
            }
            output += Self.adaptedDeclarations(String(rest[start.upperBound ..< end]))
            rest = rest[end...]
        }
        output += rest
        return output
    }

    /// One `style` value with its colour declarations adapted.
    static func adaptedDeclarations(_ style: String) -> String {
        let declarations = style.split(separator: ";", omittingEmptySubsequences: false)
        return declarations.map { Self.adaptedDeclaration($0) }.joined(separator: ";")
    }

    private static func adaptedDeclaration(_ declaration: Substring) -> String {
        guard let colon = declaration.firstIndex(of: ":") else { return String(declaration) }
        let property = declaration[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        let value = declaration[declaration.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        let adapted: String? = switch property {
        case "color": CSSColor(value).map { $0.with(Self.foreground($0.rgb)).css }
        case "background-color", "background": CSSColor(value).map { $0.with(Self.background($0.rgb)).css }
        default: nil
        }
        guard let adapted else { return String(declaration) }
        return "\(property):\(adapted)"
    }

    /// A text colour readable on ``page``.
    static func foreground(_ color: RGB) -> RGB {
        guard color.contrastRatio(against: self.page) < self.minimumContrast else { return color }
        var flipped = color.withInvertedLightness()
        while flipped.contrastRatio(against: self.page) < self.minimumContrast {
            flipped = flipped.lightened(by: 0.1)
        }
        return flipped
    }

    /// A background colour on which ``text`` stays readable.
    static func background(_ color: RGB) -> RGB {
        guard color.contrastRatio(against: self.text) < self.minimumContrast else { return color }
        var flipped = color.withInvertedLightness()
        while flipped.contrastRatio(against: self.text) < self.minimumContrast {
            flipped = flipped.darkened(by: 0.1)
        }
        return flipped
    }
}

/// A CSS colour value of the forms `#rgb`, `#rrggbb`, `rgb()`, `rgba()`,
/// `hsl()` and `hsla()`.
struct CSSColor: Equatable {
    let rgb: RGB
    /// Alpha of an `rgba()` or `hsla()` value, kept as written.
    let alpha: String?

    init(rgb: RGB, alpha: String?) {
        self.rgb = rgb
        self.alpha = alpha
    }

    init?(_ value: String) {
        let lowered = value
            .lowercased()
            .replacingOccurrences(of: "!important", with: "")
            .trimmingCharacters(in: .whitespaces)
        if lowered.hasPrefix("#") {
            var hex = String(lowered.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard let rgb = RGB(hexString: hex) else { return nil }
            self.init(rgb: rgb, alpha: nil)
            return
        }
        let isHSL = lowered.hasPrefix("hsl")
        guard isHSL || lowered.hasPrefix("rgb"), let open = lowered.firstIndex(of: "("), lowered.hasSuffix(")") else {
            return nil
        }
        let parts = lowered[lowered.index(after: open) ..< lowered.index(before: lowered.endIndex)]
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            .map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        guard let rgb = isHSL ? Self.hsl(parts) : Self.rgb(parts) else { return nil }
        self.init(rgb: rgb, alpha: parts.count == 4 ? parts[3] : nil)
    }

    private static func rgb(_ parts: [String]) -> RGB? {
        let channels = parts.prefix(3).compactMap { Double($0) }
        guard channels.count == 3, channels.allSatisfy({ (0 ... 255).contains($0) }) else { return nil }
        return RGB(r: channels[0] / 255, g: channels[1] / 255, b: channels[2] / 255)
    }

    /// Hue in degrees, saturation and lightness in percent.
    private static func hsl(_ parts: [String]) -> RGB? {
        guard parts[1].hasSuffix("%"), parts[2].hasSuffix("%"),
              let hue = Double(parts[0].replacingOccurrences(of: "deg", with: "")),
              let saturation = Double(parts[1].dropLast()), (0 ... 100).contains(saturation),
              let lightness = Double(parts[2].dropLast()), (0 ... 100).contains(lightness)
        else { return nil }
        let turned = hue.truncatingRemainder(dividingBy: 360)
        return RGB.fromHSL(
            hue: turned < 0 ? turned + 360 : turned, saturation: saturation / 100, lightness: lightness / 100
        )
    }

    func with(_ rgb: RGB) -> CSSColor {
        CSSColor(rgb: rgb, alpha: self.alpha)
    }

    var css: String {
        let channels = [self.rgb.r, self.rgb.g, self.rgb.b].map { Int(($0 * 255).rounded()) }
        if let alpha {
            return "rgba(\(channels[0]),\(channels[1]),\(channels[2]),\(alpha))"
        }
        return "#" + channels.map { String(format: "%02x", $0) }.joined()
    }
}

extension RGB {
    /// The same hue and saturation with the HSL lightness turned around.
    func withInvertedLightness() -> RGB {
        let high = max(self.r, self.g, self.b)
        let low = min(self.r, self.g, self.b)
        let lightness = (high + low) / 2
        guard high > low else { return RGB(r: 1 - lightness, g: 1 - lightness, b: 1 - lightness) }
        let delta = high - low
        let saturation = delta / (1 - abs(2 * lightness - 1))
        var hue: Double = switch high {
        case self.r: ((self.g - self.b) / delta).truncatingRemainder(dividingBy: 6)
        case self.g: (self.b - self.r) / delta + 2
        default: (self.r - self.g) / delta + 4
        }
        hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
        return RGB.fromHSL(hue: hue, saturation: saturation, lightness: 1 - lightness)
    }

    static func fromHSL(hue: Double, saturation: Double, lightness: Double) -> RGB {
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let section = hue / 60
        let second = chroma * (1 - abs(section.truncatingRemainder(dividingBy: 2) - 1))
        let (red, green, blue): (Double, Double, Double) = switch section {
        case ..<1: (chroma, second, 0)
        case ..<2: (second, chroma, 0)
        case ..<3: (0, chroma, second)
        case ..<4: (0, second, chroma)
        case ..<5: (second, 0, chroma)
        default: (chroma, 0, second)
        }
        let offset = lightness - chroma / 2
        let clamp: (Double) -> Double = { min(1, max(0, $0 + offset)) }
        return RGB(r: clamp(red), g: clamp(green), b: clamp(blue))
    }
}

// MARK: - Author colours outside HTML

/// Colours an author picked in Stud.IP, for the native Courseware blocks.
public enum AuthorColor {
    /// `hex` as an accent (icon, line, border) on the page: unchanged in
    /// light mode, turned around like inline HTML colours in dark mode.
    public static func onPage(_ hex: String, dark: Bool) -> Color {
        guard let rgb = RGB(hexString: hex) else { return .primary }
        return (dark ? HtmlDarkColors.foreground(rgb) : rgb).color
    }

    /// `hex` as a surface, together with the text colour (black or white)
    /// that reads best on it.
    public static func surface(_ hex: String) -> (fill: Color, text: Color) {
        guard let rgb = RGB(hexString: hex) else { return (.gray, .white) }
        let text: RGB = rgb.contrastRatio(against: .white) >= rgb.contrastRatio(against: .black) ? .white : .black
        return (rgb.color, text.color)
    }
}
