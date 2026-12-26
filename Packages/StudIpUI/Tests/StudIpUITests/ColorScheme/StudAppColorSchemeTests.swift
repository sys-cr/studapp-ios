//
//  StudAppColorSchemeTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Choice rules and WCAG 2.2 AA for every colour scheme, built-in and
//  derived from a school's accent: text 4.5:1 (1.4.3), 7:1 with increased
//  contrast, non-text 3:1 (1.4.11).
//

@testable import StudIpUI
import XCTest

final class StudAppColorSchemeTests: XCTestCase {
    private let page = [RGB(hex: 0xFFFFFF), RGB(hex: 0xF2F2F7)]
    private let pageDark = [RGB(hex: 0x0F1217), RGB(hex: 0x1B2129)]
    private let tertiary = [RGB(hex: 0xE5E5EA), RGB(hex: 0x2A323D)]

    /// Built-ins plus schemes derived from plain and awkward school accents:
    /// a blue, a green (far too light for text), a near-black and white.
    private var allSchemes: [StudAppColorScheme] {
        StudAppColorScheme.builtIn + ["#00509B", "#C8D317", "#101010", "#FFFFFF"].compactMap {
            StudAppColorScheme.location(accentHex: $0)
        }
    }

    // MARK: - Choice

    func test_auroraIsTheDefaultWithoutASchoolScheme() {
        XCTAssertEqual(StudAppColorScheme.resolve(selectedID: nil, location: nil).id, "aurora")
    }

    func test_theSchoolSchemeIsTheDefaultWhenDelivered() {
        let school = StudAppColorScheme.location(accentHex: "#00509B")
        XCTAssertEqual(StudAppColorScheme.resolve(selectedID: nil, location: school).id, StudAppColorScheme.locationID)
    }

    func test_theUsersChoiceWinsOverTheSchoolScheme() {
        let school = StudAppColorScheme.location(accentHex: "#00509B")
        XCTAssertEqual(StudAppColorScheme.resolve(selectedID: "forest", location: school).id, "forest")
    }

    func test_aChoiceThatNoLongerExistsFallsBackToTheDefault() {
        XCTAssertEqual(StudAppColorScheme.resolve(selectedID: "gone", location: nil).id, "aurora")
        XCTAssertEqual(
            StudAppColorScheme.resolve(selectedID: StudAppColorScheme.locationID, location: nil).id,
            "aurora"
        )
    }

    func test_pickerOrderPutsAuroraFirstAndTheSchoolNext() {
        let school = StudAppColorScheme.location(accentHex: "#00509B")
        XCTAssertEqual(
            StudAppColorScheme.choices(location: school).map(\.id),
            [
                "aurora", StudAppColorScheme.locationID, "studip", "graphite", "lagoon", "glacier",
                "forest", "night", "sunset", "sunrise", "bonbon"
            ]
        )
        XCTAssertEqual(StudAppColorScheme.choices(location: nil).first?.id, "aurora")
    }

    func test_thePickerGridStaysEvenBelowTheWideCards() {
        // The school, Aurora and Stud.IP take full width; the rest fill two columns.
        XCTAssertEqual((StudAppColorScheme.builtIn.count - 2) % 2, 0)
    }

    func test_aSchoolAccentThatIsNoColourGivesNoScheme() {
        XCTAssertNil(StudAppColorScheme.location(accentHex: nil))
        XCTAssertNil(StudAppColorScheme.location(accentHex: "blue"))
        XCTAssertNil(StudAppColorScheme.location(accentHex: "#12345"))
    }

    /// Without a hue to vary, the derived tones would look alike.
    func test_aGreyAccentTakesTheTonesOfGraphite() {
        for accent in ["#000000", "#FFFFFF", "#808080", "#787C80"] {
            XCTAssertEqual(
                StudAppColorScheme.location(accentHex: accent)?.palette, StudAppColorScheme.graphite.palette, accent
            )
        }
        XCTAssertNotEqual(
            StudAppColorScheme.location(accentHex: "#00509B")?.palette, StudAppColorScheme.graphite.palette
        )
    }

    func test_everySchemeHasNineCourseTonesAndABand() {
        for scheme in self.allSchemes {
            XCTAssertEqual(scheme.palette.count, 9, scheme.id)
            XCTAssertGreaterThanOrEqual(scheme.band.count, 3, scheme.id)
        }
    }

    // MARK: - WCAG 2.2

    func test_accentTextMeetsTheTextMinimumOnPageAndCard() {
        for scheme in self.allSchemes {
            self.assert(scheme.text.light, on: self.page, 4.5, "\(scheme.id) text light")
            self.assert(scheme.text.dark, on: self.pageDark, 4.5, "\(scheme.id) text dark")
        }
    }

    func test_increasedContrastReachesSevenToOne() {
        for scheme in self.allSchemes {
            self.assert(scheme.text.lightHigh, on: self.page, 7, "\(scheme.id) text light, increased")
            self.assert(scheme.text.darkHigh, on: self.pageDark, 7, "\(scheme.id) text dark, increased")
        }
    }

    func test_accentGlyphsStandOutOnEverySurface() {
        for scheme in self.allSchemes {
            self.assert(scheme.text.light, on: self.page + [self.tertiary[0]], 3, "\(scheme.id) glyph light")
            self.assert(scheme.text.dark, on: self.pageDark + [self.tertiary[1]], 3, "\(scheme.id) glyph dark")
        }
    }

    func test_accentTextIsReadableOnItsSoftTint() {
        for scheme in self.allSchemes {
            self.assert(scheme.text.light, on: [RGB(hex: scheme.soft.light)], 4.5, "\(scheme.id) on soft light")
            self.assert(scheme.text.dark, on: [RGB(hex: scheme.soft.dark)], 4.5, "\(scheme.id) on soft dark")
        }
    }

    func test_whiteLetteringIsReadableOnTheFill() {
        for scheme in self.allSchemes {
            let white = RGB(hex: 0xFFFFFF)
            self.assert(scheme.fill.light, on: [white], 4.5, "\(scheme.id) fill light")
            self.assert(scheme.fill.dark, on: [white], 4.5, "\(scheme.id) fill dark")
            self.assert(scheme.fill.lightHigh, on: [white], 7, "\(scheme.id) fill light, increased")
            self.assert(scheme.fill.darkHigh, on: [white], 7, "\(scheme.id) fill dark, increased")
        }
    }

    func test_everyCourseToneCarriesReadableText() {
        for scheme in self.allSchemes {
            for (group, tone) in scheme.palette.enumerated() {
                let text = StudAppColorScheme.prefersDarkText(on: tone) ? RGB(hex: 0x000000) : RGB(hex: 0xFFFFFF)
                let value = text.contrastRatio(against: RGB(hex: tone))
                XCTAssertGreaterThanOrEqual(value, 4.5, String(format: "%@ group %d: %.2f:1", scheme.id, group, value))
            }
        }
    }

    // MARK: - Helpers

    private func assert(_ colour: UInt32, on surfaces: [RGB], _ minimum: Double, _ what: String) {
        let value = RGB(hex: colour).minimumContrast(on: surfaces)
        XCTAssertGreaterThanOrEqual(value, minimum, String(format: "%@: %.2f:1", what, value))
    }
}
