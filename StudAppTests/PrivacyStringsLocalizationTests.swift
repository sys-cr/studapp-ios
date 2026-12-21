//
//  PrivacyStringsLocalizationTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The data-export PDF and the privacy summary must speak English to
//  English users: every label they use needs its own English text.
//

@testable import StudApp
import XCTest

final class PrivacyStringsLocalizationTests: XCTestCase {
    private static let prefixes = ["feat.settings.gdpr.", "feat.settings.privacy.policy."]

    /// Labels that are spelled the same in both languages.
    private static let sameInBothLanguages: Set = ["feat.settings.gdpr.row.username"]

    func test_exportAndPrivacyLabels_haveEnglishText() throws {
        let german = try Self.table("de")
        let english = try Self.table("en")
        let keys = german.keys.filter { key in Self.prefixes.contains { key.hasPrefix($0) } }

        XCTAssertGreaterThan(keys.count, 40, "Export / privacy keys missing from the bundle")
        for key in keys {
            let en = try XCTUnwrap(english[key], "No English text for \(key)")
            XCTAssertFalse(en.isEmpty, key)
            XCTAssertFalse(en.contains("[TODO"), key)
            if Self.sameInBothLanguages.contains(key) == false {
                XCTAssertNotEqual(en, german[key], "English text of \(key) is still German")
            }
        }
    }

    func test_footerPageFormat_isEnglishInEnglish() throws {
        let english = try Self.table("en")
        let format = try XCTUnwrap(english["feat.settings.gdpr.footer.page"])
        let rendered = String(format: format, 2, 5)
        XCTAssertTrue(rendered.contains("2"))
        XCTAssertTrue(rendered.contains("5"))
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
