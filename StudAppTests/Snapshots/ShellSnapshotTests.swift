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

    /// Quick access with everything an institution can offer: its links
    /// and support by likely need, then the app's help, support and website.
    /// The links arrive in another order on purpose.
    func testSettingsQuickAccess() throws {
        let store = Self.freshDefaults()
        let links = try [
            ExternalLink(type: .library, url: XCTUnwrap(URL(string: "https://bibliothek.example.edu"))),
            ExternalLink(type: .itHelp, url: XCTUnwrap(URL(string: "https://it.example.edu"))),
            ExternalLink(type: .homepage, url: XCTUnwrap(URL(string: "https://www.example.edu"))),
            ExternalLink(type: .campusManagement, url: XCTUnwrap(URL(string: "https://campus.example.edu")))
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

    /// The profile card with a picture, and below it one without. The loader
    /// serves a plain tone and has it in memory before the render.
    func testProfileCard() async throws {
        let host = "studip.example.org"
        let picture = try XCTUnwrap(URL(string: "https://\(host)/pictures/user/u1_medium.png"))
        let loader = Self.solidPictureLoader(serving: picture)
        for size in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
            let points = UIFontMetrics(forTextStyle: .headline).scaledValue(
                for: 52, compatibleWith: UITraitCollection(preferredContentSizeCategory: size)
            )
            _ = try await loader.image(at: picture, maxPixel: Int((points * 3).rounded(.up)), allowedHost: host)
        }

        assertSnapshotMatrix("settings_profile_card") {
            VStack(spacing: Spacing.l) {
                ProfileCardView(viewModel: Self.profile(picture: picture), loader: loader, allowedHost: host)
                ProfileCardView(viewModel: Self.profile(picture: nil), loader: loader, allowedHost: host)
                Spacer()
            }
            .padding(Spacing.l)
        }
    }

    private static func profile(picture: URL?) -> ProfileViewModel {
        ProfileViewModel(initialState: .loaded(
            UserProfile(
                id: "u1", orgId: "org", username: "mmuster", formattedName: "Maxi Muster",
                givenName: "Maxi", familyName: "Muster", namePrefix: nil, nameSuffix: nil,
                role: .autor, email: "maxi@example.org", avatarURL: picture
            ),
            organizationTitle: "Universität Nordstadt"
        ))
    }

    /// Serves one plain tone for `picture` and nothing for any other address.
    private static func solidPictureLoader(serving picture: URL) -> RemoteImageLoader {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).pngData { context in
            UIColor(red: 0.18, green: 0.49, blue: 0.42, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        return RemoteImageLoader { url in
            let response = HTTPURLResponse(
                url: url, statusCode: url == picture ? 200 : 404, httpVersion: nil,
                headerFields: ["Content-Type": "image/png"]
            )
            return (png, response ?? URLResponse())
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
        store.set("de", forKey: AppLanguagePreference.resolvedKey)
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
