//
//  TextContrastTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

#if canImport(UIKit)
    @testable import StudIpUI
    import UIKit
    import XCTest

    /// WCAG 2.2 contrast of the text tokens against every surface they are
    /// drawn on, resolved from the same assets the views use.
    ///
    /// A rendered check catches a pairing only on the screens somebody wrote a
    /// test for; this one catches it the moment a colour moves, on every
    /// combination at once, and says by how much it misses.
    final class TextContrastTests: XCTestCase {
        /// Body text, the threshold that applies to everything here.
        private let minimumRatio = 4.5

        private func resolve(_ name: String, dark: Bool) -> UIColor {
            let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
            guard let colour = UIColor(named: name, in: StudAppColor.assetBundle, compatibleWith: traits) else {
                XCTFail("Colour asset \(name) is missing")
                return .black
            }
            return colour.resolvedColor(with: traits)
        }

        private func luminance(_ colour: UIColor) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            colour.getRed(&r, green: &g, blue: &b, alpha: &a)
            func channel(_ value: CGFloat) -> Double {
                let v = Double(value)
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
        }

        /// A translucent layer resolved over its opaque base, because a pill
        /// is not drawn on the colour it declares but on the mix.
        private func composite(_ layer: UIColor, over base: UIColor, alpha: CGFloat) -> UIColor {
            var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
            var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
            layer.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
            base.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
            return UIColor(
                red: lr * alpha + br * (1 - alpha),
                green: lg * alpha + bg * (1 - alpha),
                blue: lb * alpha + bb * (1 - alpha),
                alpha: 1
            )
        }

        private func ratio(_ a: UIColor, _ b: UIColor) -> Double {
            let (x, y) = (self.luminance(a), self.luminance(b))
            return (max(x, y) + 0.05) / (min(x, y) + 0.05)
        }

        /// Asserts one foreground against several surfaces, naming the worst.
        private func assertReadable(
            _ foreground: String,
            on surfaces: [String],
            dark: Bool,
            file: StaticString = #filePath,
            line: UInt = #line
        ) {
            let text = self.resolve(foreground, dark: dark)
            for surface in surfaces {
                let value = self.ratio(text, self.resolve(surface, dark: dark))
                XCTAssertGreaterThanOrEqual(
                    value,
                    self.minimumRatio,
                    String(
                        format: "%@ on %@ (%@): %.2f:1",
                        foreground, surface, dark ? "dark" : "light", value
                    ),
                    file: file,
                    line: line
                )
            }
        }

        private let surfaces = ["Background", "BackgroundSecondary", "BackgroundTertiary"]

        /// Body text - the chat's own bubbles aside, every message and row
        /// title - is the system label colour, not an asset of ours. It is
        /// checked here all the same, because the chat audit leaves contrast
        /// to this test: on that screen the audit's image analysis came out
        /// pass or fail at random for text measuring 18:1.
        /// The strip under a course head tints the secondary background with
        /// the course's own tone, and the room line sits on that mix. Every
        /// scheme brings its own nine tones, so the pairing is checked for all
        /// of them rather than for the one that happened to be active.
        func test_secondaryTextIsReadableOnTheTintedCourseStrip() {
            let schemes = StudAppColorScheme.builtIn + ["#00509B", "#C8D317", "#101010", "#FFFFFF"]
                .compactMap { StudAppColorScheme.location(accentHex: $0) }
            for dark in [false, true] {
                let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
                let texts = [
                    ("TextSecondary", self.resolve("TextSecondary", dark: dark)),
                    ("label", UIColor.label.resolvedColor(with: traits))
                ]
                let base = self.resolve("BackgroundSecondary", dark: dark)
                for scheme in schemes {
                    for (group, tone) in scheme.palette.enumerated() {
                        let surface = self.composite(self.colour(hex: tone), over: base, alpha: 0.16)
                        for (name, text) in texts {
                            let value = self.ratio(text, surface)
                            XCTAssertGreaterThanOrEqual(
                                value,
                                self.minimumRatio,
                                String(
                                    format: "%@ on %@ group %d (%@): %.2f:1",
                                    name, scheme.id, group, dark ? "dark" : "light", value
                                )
                            )
                        }
                    }
                }
            }
        }

        private func colour(hex: UInt32) -> UIColor {
            UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }

        func test_primaryTextIsReadableOnEverySurface() {
            for dark in [false, true] {
                let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
                let text = UIColor.label.resolvedColor(with: traits)
                for surface in self.surfaces {
                    let value = self.ratio(text, self.resolve(surface, dark: dark))
                    XCTAssertGreaterThanOrEqual(
                        value,
                        self.minimumRatio,
                        String(format: "label on %@ (%@): %.2f:1", surface, dark ? "dark" : "light", value)
                    )
                }
            }
        }

        func test_secondaryTextIsReadableOnEverySurface() {
            for dark in [false, true] {
                self.assertReadable("TextSecondary", on: self.surfaces, dark: dark)
            }
        }

        /// The danger colour is used as lettering, not only as a fill: error
        /// hints, failed sends, destructive rows. They do not all sit on the
        /// page - the validation line of the calendar sheet and the retry hint
        /// of the new-chat sheet live in grouped form sections, which are drawn
        /// on the secondary surface - so this checks every surface the app has.
        /// The tinted pills are a different pairing and are measured below.
        func test_dangerColourIsReadableAsLettering() {
            for dark in [false, true] {
                self.assertReadable("DangerOnSurface", on: self.surfaces, dark: dark)
            }
        }

        /// The danger pill carries text in both modes, which the signal red
        /// did not: on its own wash it reached 3.75:1 in light and 4.27:1 in
        /// dark. The fill and the icons keep the signal colour.
        func test_dangerPillIsReadableInBothModes() {
            for dark in [false, true] {
                let fill = self.resolve("SemanticDanger", dark: dark)
                let pill = self.composite(fill, over: self.resolve("Background", dark: dark), alpha: 0.16)
                let value = self.ratio(self.resolve("DangerOnSurface", dark: dark), pill)
                XCTAssertGreaterThanOrEqual(
                    value,
                    self.minimumRatio,
                    String(format: "danger pill (%@): %.2f:1", dark ? "dark" : "light", value)
                )
            }
        }

        /// Status pills letter on a 16 % wash of their own semantic colour,
        /// which is a far tighter pairing than the same text on the page: the
        /// signal colours themselves reach only 2.75:1 (success) and 2.36:1
        /// (info) in light mode. They keep the fills and the icons, the
        /// lettering steps down instead.
        ///
        /// Warning has no pill of its own today. Were one introduced it would
        /// need the same stepped-down shade - at 1.89:1 it is the worst of the
        /// three - but a token nothing uses does not belong in the palette.
        func test_statusPillsAreReadableInBothModes() {
            for (fill, lettering) in [
                ("SemanticSuccess", "SuccessOnSurface"),
                ("SemanticInfo", "InfoOnSurface")
            ] {
                for dark in [false, true] {
                    let pill = self.composite(
                        self.resolve(fill, dark: dark),
                        over: self.resolve("Background", dark: dark),
                        alpha: 0.16
                    )
                    let value = self.ratio(self.resolve(lettering, dark: dark), pill)
                    XCTAssertGreaterThanOrEqual(
                        value,
                        self.minimumRatio,
                        String(format: "%@ pill (%@): %.2f:1", fill, dark ? "dark" : "light", value)
                    )
                }
            }
        }
    }
#endif
