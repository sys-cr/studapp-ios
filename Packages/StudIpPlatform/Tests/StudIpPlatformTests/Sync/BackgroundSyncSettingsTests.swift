//
// BackgroundSyncSettingsTests.swift
// StudIpPlatformTests / Sync
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// – Smoke tests for the UserDefaults persistence of the
// background-sync toggles + `lastSyncAt` stamp.
//

@testable import StudIpPlatform
import XCTest

final class BackgroundSyncSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        self.suiteName = "test.de.studapp2.open.bg-sync-settings.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        self.defaults = nil
        self.suiteName = nil
        super.tearDown()
    }

    // MARK: - Site interval

    func test_refreshInterval_isTheSitesWhenItNamesFifteenMinutesOrMore() {
        let settings = BackgroundSyncSettings(defaults: defaults)
        XCTAssertNil(settings.siteRefreshMinutes)
        XCTAssertEqual(settings.refreshInterval(default: 1_800), 1_800, "no site value: the app default")

        settings.siteRefreshMinutes = 60
        XCTAssertEqual(settings.refreshInterval(default: 1_800), 3_600)
        XCTAssertEqual(BackgroundSyncSettings(defaults: self.defaults).siteRefreshMinutes, 60, "persisted")

        settings.siteRefreshMinutes = 15
        XCTAssertEqual(settings.refreshInterval(default: 1_800), 900)

        settings.siteRefreshMinutes = 5
        XCTAssertEqual(settings.refreshInterval(default: 1_800), 1_800, "below 15 minutes is ignored")

        settings.siteRefreshMinutes = nil
        XCTAssertEqual(settings.refreshInterval(default: 1_800), 1_800)
    }

    // MARK: - Defaults

    func test_SYNC_init_setsBackgroundSyncTrueByDefault() {
        let settings = BackgroundSyncSettings(defaults: defaults)
        XCTAssertTrue(
            settings.isBackgroundSyncEnabled,
            "Background sync is privacy-okay (purely local polling, no external trackers) – default `true`."
        )
    }

    func test_SYNC_init_keepsExistingFalseValue() {
        // Explicitly write `false` before init – init must not overwrite
        // it with the default `true`.
        self.defaults.set(false, forKey: BackgroundSyncSettings.Key.backgroundSyncEnabled)
        let settings = BackgroundSyncSettings(defaults: defaults)
        XCTAssertFalse(settings.isBackgroundSyncEnabled)
    }

    func test_SYNC_notifications_defaultFalse() {
        let settings = BackgroundSyncSettings(defaults: defaults)
        XCTAssertFalse(
            settings.areNotificationsEnabled,
            "Notifications are opt-in – we request OS permission only at toggle-on (Apple HIG)."
        )
    }

    func test_SYNC_lastSyncAt_defaultNil() {
        let settings = BackgroundSyncSettings(defaults: defaults)
        XCTAssertNil(settings.lastSyncAt)
    }

    // MARK: - Roundtrip

    func test_SYNC_backgroundSync_roundtrip() {
        let settings = BackgroundSyncSettings(defaults: defaults)
        settings.isBackgroundSyncEnabled = false
        XCTAssertFalse(settings.isBackgroundSyncEnabled)
        settings.isBackgroundSyncEnabled = true
        XCTAssertTrue(settings.isBackgroundSyncEnabled)
    }

    func test_SYNC_notifications_roundtrip() {
        let settings = BackgroundSyncSettings(defaults: defaults)
        settings.areNotificationsEnabled = true
        XCTAssertTrue(settings.areNotificationsEnabled)
        settings.areNotificationsEnabled = false
        XCTAssertFalse(settings.areNotificationsEnabled)
    }

    func test_SYNC_lastSyncAt_roundtrip() {
        let settings = BackgroundSyncSettings(defaults: defaults)
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        settings.lastSyncAt = stamp
        XCTAssertEqual(settings.lastSyncAt, stamp)
    }
}
