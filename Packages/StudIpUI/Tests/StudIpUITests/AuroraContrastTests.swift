//
//  AuroraContrastTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  WCAG 2.2 contrast of text where it actually sits: on the Aurora wash
//  of the edit bar and sheet tops, on every opaque
//  surface, for every colour scheme. Colors are resolved from the asset
//  catalog and the system colors for each appearance. The wash is each
//  scheme's band at the surface's opacity over the background,
//  sampled at every stop and between stops, without blur and without
//  the material on top – both only pull it towards the base, so this is
//  the worst case.
//

#if canImport(UIKit)

    @testable import StudIpUI
    import SwiftUI
    import UIKit
    import XCTest

    final class AuroraContrastTests: XCTestCase {
        /// WCAG 1.4.3 body text.
        private static let textMinimum = 4.5

        private static let styles: [UIUserInterfaceStyle] = [.light, .dark]
        private static let contrasts: [UIAccessibilityContrast] = [.normal, .high]

        // MARK: - Text on the wash

        func test_sheetTop_primaryAndSecondaryText_meetBodyTextMinimum() throws {
            for style in Self.styles {
                try self.assertText(
                    [.label, Self.textSecondary],
                    onWash: StudAppAuroraWash.sheetTop,
                    style: style,
                    surface: "sheet top"
                )
            }
        }

        func test_editBar_primaryText_meetsBodyTextMinimum() throws {
            for style in Self.styles {
                try self.assertText([.label], onWash: StudAppAuroraWash.editBar, style: style, surface: "edit bar")
            }
        }

        // MARK: - Plain surfaces

        /// Secondary text on every opaque surface the app puts it on
        /// (page background, section labels between cards, empty states).
        func test_secondaryText_onPlainSurfaces_meetsBodyTextMinimum() throws {
            for style in Self.styles {
                for contrast in Self.contrasts {
                    let traits = Self.traits(style, contrast: contrast)
                    for (name, surface) in try Self.plainSurfaces(traits) {
                        let ratio = Self.ratio(text: Self.textSecondary, on: surface, traits: traits)
                        XCTAssertGreaterThanOrEqual(
                            ratio, Self.textMinimum, "secondary on \(name), \(style.name), \(contrast.rawValue)"
                        )
                    }
                }
            }
        }

        /// The token must still read as secondary next to primary text.
        func test_secondaryText_staysDistinctFromPrimary() {
            for style in Self.styles {
                let traits = Self.traits(style, contrast: .normal)
                let text = RGB(Self.textSecondary.resolvedColor(with: traits))
                let label = RGB(UIColor.label.resolvedColor(with: traits))
                XCTAssertGreaterThanOrEqual(RGB.contrast(text, label), 2, "secondary vs label, \(style.name)")
            }
        }

        // MARK: - Helpers

        private static var textSecondary: UIColor {
            UIColor(named: "TextSecondary", in: .module, compatibleWith: nil) ?? .magenta
        }

        private func assertText(
            _ colors: [UIColor],
            onWash opacity: Double,
            style: UIUserInterfaceStyle,
            surface: String
        ) throws {
            for contrast in Self.contrasts {
                let traits = Self.traits(style, contrast: contrast)
                for wash in try Self.washSamples(opacity: opacity, traits: traits) {
                    for color in colors {
                        let ratio = Self.ratio(text: color, on: wash, traits: traits)
                        XCTAssertGreaterThanOrEqual(
                            ratio, Self.textMinimum, "\(surface), \(style.name), \(contrast.rawValue), wash \(wash)"
                        )
                    }
                }
            }
        }

        private static func traits(
            _ style: UIUserInterfaceStyle,
            contrast: UIAccessibilityContrast
        ) -> UITraitCollection {
            UITraitCollection { traits in
                traits.userInterfaceStyle = style
                traits.accessibilityContrast = contrast
            }
        }

        /// Asset color resolved for `traits` (a named color is dynamic until
        /// resolved, and would otherwise report its light variant).
        private static func asset(_ name: String, _ traits: UITraitCollection) throws -> UIColor {
            try XCTUnwrap(UIColor(named: name, in: .module, compatibleWith: traits)).resolvedColor(with: traits)
        }

        /// Every colour scheme's band at `opacity` over the background,
        /// sampled at 33 points along the band, including school schemes
        /// derived from a typical, a pale, a near-black and a white accent.
        private static func washSamples(opacity: Double, traits: UITraitCollection) throws -> [RGB] {
            let base = try RGB(self.asset("Background", traits))
            return Self.schemes.flatMap { scheme in
                (0 ... 32).map { step in
                    let hex = StudAppGradient.sample(scheme.band, at: Double(step) / 32)
                    return RGB(UIColor(
                        red: CGFloat((hex >> 16) & 0xFF) / 255,
                        green: CGFloat((hex >> 8) & 0xFF) / 255,
                        blue: CGFloat(hex & 0xFF) / 255,
                        alpha: 1
                    )).over(base, alpha: opacity)
                }
            }
        }

        private static var schemes: [StudAppColorScheme] {
            StudAppColorScheme.builtIn + ["#00509B", "#C8D317", "#101010", "#FFFFFF"].compactMap {
                StudAppColorScheme.location(accentHex: $0)
            }
        }

        /// The soft accent tint of every scheme, for the given appearance.
        private static func softTints(_ traits: UITraitCollection) -> [(String, RGB)] {
            self.schemes.map { scheme in
                let hex = scheme.soft.value(
                    dark: traits.userInterfaceStyle == .dark,
                    highContrast: traits.accessibilityContrast == .high
                )
                let colour = UIColor(
                    red: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: 1
                )
                return ("\(scheme.id) soft tint", RGB(colour))
            }
        }

        /// Opaque surfaces under secondary text: the app backgrounds, the
        /// brand-tinted pill, the system (grouped) backgrounds of lists and
        /// sheets, and the home-screen widget surface (tertiary fill over
        /// the system background).
        private static func plainSurfaces(_ traits: UITraitCollection) throws -> [(String, RGB)] {
            let assets = try ["Background", "BackgroundSecondary", "BackgroundTertiary"]
                .map { try ($0, RGB(self.asset($0, traits))) } + Self.softTints(traits)
            let system: [(String, UIColor)] = [
                ("systemBackground", .systemBackground),
                ("secondarySystemBackground", .secondarySystemBackground),
                ("tertiarySystemBackground", .tertiarySystemBackground),
                ("systemGroupedBackground", .systemGroupedBackground),
                ("secondarySystemGroupedBackground", .secondarySystemGroupedBackground)
            ]
            let resolved = system.map { ($0.0, RGB($0.1.resolvedColor(with: traits))) }
            let fill = UIColor.tertiarySystemFill.resolvedColor(with: traits)
            var fillAlpha: CGFloat = 0
            fill.getRed(nil, green: nil, blue: nil, alpha: &fillAlpha)
            let widget = RGB(fill).over(
                RGB(UIColor.systemBackground.resolvedColor(with: traits)),
                alpha: Double(fillAlpha)
            )
            return assets + resolved + [("widget surface", widget)]
        }

        private static func ratio(text: UIColor, on background: RGB, traits: UITraitCollection) -> Double {
            let resolved = text.resolvedColor(with: traits)
            var alpha: CGFloat = 0
            resolved.getRed(nil, green: nil, blue: nil, alpha: &alpha)
            return RGB.contrast(RGB(resolved).over(background, alpha: Double(alpha)), background)
        }
    }

    /// sRGB color with components in 0...1.
    private struct RGB: CustomStringConvertible {
        let red: Double
        let green: Double
        let blue: Double

        init(_ red: Double, _ green: Double, _ blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        init(_ color: UIColor) {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            self.init(Double(red), Double(green), Double(blue))
        }

        var description: String {
            String(format: "#%02X%02X%02X", Int(self.red * 255), Int(self.green * 255), Int(self.blue * 255))
        }

        func over(_ base: RGB, alpha: Double) -> RGB {
            RGB(
                self.red * alpha + base.red * (1 - alpha),
                self.green * alpha + base.green * (1 - alpha),
                self.blue * alpha + base.blue * (1 - alpha)
            )
        }

        func mixed(with other: RGB, amount: Double) -> RGB {
            other.over(self, alpha: amount)
        }

        var luminance: Double {
            func linear(_ channel: Double) -> Double {
                channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(self.red) + 0.7152 * linear(self.green) + 0.0722 * linear(self.blue)
        }

        static func contrast(_ lhs: RGB, _ rhs: RGB) -> Double {
            let lighter = max(lhs.luminance, rhs.luminance)
            let darker = min(lhs.luminance, rhs.luminance)
            return (lighter + 0.05) / (darker + 0.05)
        }
    }

    private extension UIUserInterfaceStyle {
        var name: String {
            self == .dark ? "dark" : "light"
        }
    }

#endif
