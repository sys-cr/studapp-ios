//
//  SystemSettingsLinkTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Rows that send the user to the iOS Settings app must land on the app's
//  own page and say so in both languages.
//

@testable import StudApp
import UIKit
import XCTest

final class SystemSettingsLinkTests: XCTestCase {
    @MainActor
    func test_url_isTheAppsOwnSettingsPage() throws {
        let url = try XCTUnwrap(SystemSettingsLink.url)
        XCTAssertEqual(url.absoluteString, UIApplication.openSettingsURLString)
    }

    func test_permissionsRow_isLocalized() throws {
        try LocalizedTable.assertTranslated("feat.settings.privacy.permissions.open_system")
        try LocalizedTable.assertTranslated("feat.settings.open_system.a11y_hint")
    }
}

/// Reads the compiled string tables of the app bundle.
enum LocalizedTable {
    static func table(_ language: String) throws -> [String: String] {
        let bundle = Bundle(for: AppDependencies.self)
        let path = try XCTUnwrap(
            bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language),
            "No \(language) string table in the app bundle"
        )
        return try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
    }

    /// The key has a German and an English text, and they differ.
    static func assertTranslated(_ key: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let german = try XCTUnwrap(self.table("de")[key], "No German text for \(key)", file: file, line: line)
        let english = try XCTUnwrap(self.table("en")[key], "No English text for \(key)", file: file, line: line)
        XCTAssertFalse(german.isEmpty, key, file: file, line: line)
        XCTAssertNotEqual(german, english, "\(key) is not translated", file: file, line: line)
    }
}

final class AppLanguageDisplayTests: XCTestCase {
    func test_name_isTheLanguagesOwnName() {
        XCTAssertEqual(AppLanguageDisplay.name(forCode: "de"), "Deutsch")
        XCTAssertEqual(AppLanguageDisplay.name(forCode: "en"), "English")
    }

    func test_name_isMissingWithoutARealLanguage() {
        XCTAssertNil(AppLanguageDisplay.name(forCode: nil))
        XCTAssertNil(AppLanguageDisplay.name(forCode: ""))
        XCTAssertNil(AppLanguageDisplay.name(forCode: "Base"))
    }

    /// The running app shows one of the two languages it ships.
    func test_currentCode_isAShippedLanguage() throws {
        let code = try XCTUnwrap(AppLanguageDisplay.currentCode())
        XCTAssertTrue(["de", "en"].contains(code), code)
    }

    func test_languageRows_areLocalized() throws {
        try LocalizedTable.assertTranslated("feat.settings.language.current.title")
        try LocalizedTable.assertTranslated("feat.settings.language.open_system")
        try LocalizedTable.assertTranslated("feat.settings.language.footer.follow")
    }
}
