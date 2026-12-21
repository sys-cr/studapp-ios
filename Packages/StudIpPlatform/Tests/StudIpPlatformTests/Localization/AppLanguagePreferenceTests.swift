//
//  AppLanguagePreferenceTests.swift
//  StudIpPlatformTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  "App language follows Stud.IP": on writes the Stud.IP language for the
//  next launch, off takes exactly that override back.
//

@testable import StudIpPlatform
import XCTest

final class AppLanguagePreferenceTests: XCTestCase {
    private let suite = "app-language-preference-tests"
    private lazy var defaults = UserDefaults(suiteName: self.suite) ?? .standard

    override func setUp() {
        super.setUp()
        self.defaults.removePersistentDomain(forName: self.suite)
    }

    /// `AppleLanguages` as written into the app's own domain; reading it
    /// through `defaults` would fall back to the system list.
    private var appleLanguages: [String]? {
        self.defaults.persistentDomain(forName: self.suite)?[AppLanguagePreference.appleLanguagesKey] as? [String]
    }

    func test_on_writesTheStudIpLanguage() {
        self.defaults.set(true, forKey: AppLanguagePreference.followKey)
        self.defaults.set("en", forKey: AppLanguagePreference.resolvedKey)

        AppLanguagePreference.applyOnLaunch(defaults: self.defaults)

        XCTAssertEqual(self.appleLanguages, ["en"])
    }

    func test_off_takesTheOverrideBack() {
        self.defaults.set(true, forKey: AppLanguagePreference.followKey)
        self.defaults.set("en", forKey: AppLanguagePreference.resolvedKey)
        AppLanguagePreference.applyOnLaunch(defaults: self.defaults)

        self.defaults.set(false, forKey: AppLanguagePreference.followKey)
        AppLanguagePreference.applyOnLaunch(defaults: self.defaults)

        XCTAssertNil(self.appleLanguages)
        XCTAssertNil(self.defaults.string(forKey: AppLanguagePreference.appliedKey))
    }

    func test_off_leavesALanguageChosenInTheSystemSettings() {
        self.defaults.set(true, forKey: AppLanguagePreference.followKey)
        self.defaults.set("en", forKey: AppLanguagePreference.resolvedKey)
        AppLanguagePreference.applyOnLaunch(defaults: self.defaults)
        self.defaults.set(["de"], forKey: AppLanguagePreference.appleLanguagesKey)

        self.defaults.set(false, forKey: AppLanguagePreference.followKey)
        AppLanguagePreference.applyOnLaunch(defaults: self.defaults)

        XCTAssertEqual(self.appleLanguages, ["de"])
    }

    func test_studIpLocalesMapToShippedLanguages() {
        XCTAssertEqual(AppLanguagePreference.mapStudIpLocale("en_GB"), "en")
        XCTAssertEqual(AppLanguagePreference.mapStudIpLocale("de_DE"), "de")
        XCTAssertNil(AppLanguagePreference.mapStudIpLocale("fr_FR"))
    }
}
