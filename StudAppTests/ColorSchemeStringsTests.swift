//
//  ColorSchemeStringsTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Every colour scheme the picker can show has a name and a description
//  in both languages, under the key the picker asks for.
//

@testable import StudApp
import StudIpUI
import XCTest

final class ColorSchemeStringsTests: XCTestCase {
    func test_everySchemeHasNameAndDetailInBothLanguages() throws {
        let school = try XCTUnwrap(StudAppColorScheme.location(accentHex: "#00509B"))
        for language in ["de", "en"] {
            let table = try Self.table(language)
            for scheme in StudAppColorScheme.choices(location: school) {
                for part in ["name", "detail"] {
                    let key = AppearanceSettingsView.stringKey(scheme.id, part)
                    let text = try XCTUnwrap(table[key], "\(language): no text for \(key)")
                    XCTAssertFalse(text.isEmpty, key)
                }
            }
        }
    }

    private static func table(_ language: String) throws -> [String: String] {
        let bundle = Bundle(for: AppDependencies.self)
        let path = try XCTUnwrap(
            bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language),
            "No \(language) string table in the app bundle"
        )
        return try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
    }
}
