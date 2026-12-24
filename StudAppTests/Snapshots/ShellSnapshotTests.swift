//
//  ShellSnapshotTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI
import XCTest

/// Reference renders of the shell surfaces: the settings form. The tab
/// bar is the system's and is left to it.
@MainActor
final class ShellSnapshotTests: XCTestCase {
    /// The densest form in the app, and the one most likely to collide once
    /// the type size grows.
    ///
    /// The form's toggles are `@AppStorage`; without a store of its own the
    /// render would show whatever the simulator last had switched on, and the
    /// reference would depend on the machine that recorded it.
    func testSettings() {
        let store = Self.freshDefaults()
        assertSnapshotMatrix("settings") {
            NavigationStack {
                SettingsView(onLogoutCompleted: {}, performLogout: {})
            }
            .defaultAppStorage(store)
            .environment(ColorSchemeProvider(defaults: store))
        }
    }

    /// Quick access with everything an institution can offer: its support and
    /// IT help first, then the app's help and support, then the other links.
    /// The links arrive in another order on purpose.
    func testSettingsQuickAccess() throws {
        let store = Self.freshDefaults()
        let links = try [
            ExternalLink(type: .library, url: XCTUnwrap(URL(string: "https://bibliothek.example.edu"))),
            ExternalLink(type: .itHelp, url: XCTUnwrap(URL(string: "https://it.example.edu"))),
            ExternalLink(type: .homepage, url: XCTUnwrap(URL(string: "https://www.example.edu")))
        ]
        assertSnapshotMatrix("settings_quick_access") {
            NavigationStack {
                SettingsView(
                    onLogoutCompleted: {},
                    performLogout: {},
                    hochschulLinks: links,
                    orgSupportEmail: "support@example.edu"
                )
            }
            .defaultAppStorage(store)
            .environment(ColorSchemeProvider(defaults: store))
        }
    }

    /// The privacy page, with the way to the iOS Settings app below the
    /// permissions.
    func testPrivacy() {
        let store = Self.freshDefaults()
        assertSnapshotMatrix("settings_privacy") {
            NavigationStack {
                PrivacySettingsView()
            }
            .defaultAppStorage(store)
        }
    }

    /// The language page: the current language, the way to the per-app
    /// language in the iOS Settings app and the Stud.IP switch.
    func testLanguage() {
        let store = Self.freshDefaults()
        assertSnapshotMatrix("settings_language") {
            NavigationStack {
                LanguageSettingsView(currentLanguageCode: "de")
            }
            .defaultAppStorage(store)
        }
    }

    /// Following Stud.IP closes the way to the iOS language and says why.
    func testLanguageFollowingStudIp() {
        let store = Self.freshDefaults()
        store.set(true, forKey: AppLanguagePreference.followKey)
        assertSnapshotMatrix("settings_language_follow") {
            NavigationStack {
                LanguageSettingsView(currentLanguageCode: "de")
            }
            .defaultAppStorage(store)
        }
    }

    private static func freshDefaults() -> UserDefaults {
        let name = "ShellSnapshotTests.settings"
        UserDefaults().removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name) ?? .standard
    }
}
