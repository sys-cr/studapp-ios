//
//  IPadSnapshotTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SnapshotTesting
@testable import StudApp
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI
import XCTest

/// Reference renders in the width of an iPad, portrait and landscape: the
/// readable content width, the settings, the sidebar and the header with the
/// button that opens the collapsed sidebar.
@MainActor
final class IPadSnapshotTests: XCTestCase {
    func testHome() {
        self.assertIPad("ipad_home") {
            HomeCoverView(
                viewModel: HomeCoverViewModel(initialState: SnapshotFixtures.homeState),
                avatarInitials: "BS",
                onSelectTab: { _ in }
            )
        }
    }

    func testCoursesBelowTheSidebarButton() {
        self.assertIPad("ipad_courses_sidebar_collapsed") {
            NavigationStack {
                CoursesView(
                    state: .loaded(SnapshotFixtures.courses),
                    searchText: .constant(""),
                    semesters: [SnapshotFixtures.semester],
                    selectedSemesterId: SnapshotFixtures.semester.id,
                    onSelect: { _ in },
                    onSelectSemester: { _ in },
                    onRetry: {}
                )
                .studAppMainNavBar(title: "tab.courses.title")
            }
            .environment(\.studAppMainToolbar, StudAppMainToolbarConfig(
                sidebarButton: { AnyView(MainSidebarButton(action: {})) },
                leading: { AnyView(StudAppAvatarBubble(initials: "BS", a11yLabel: "Profil", action: {})) }
            ))
        }
    }

    func testSettings() {
        let name = "IPadSnapshotTests.settings"
        UserDefaults().removePersistentDomain(forName: name)
        let store = UserDefaults(suiteName: name) ?? .standard
        self.assertIPad("ipad_settings") {
            NavigationStack {
                SettingsView(onLogoutCompleted: {}, performLogout: {})
            }
            .defaultAppStorage(store)
            .environment(ColorSchemeProvider(defaults: store))
        }
    }

    /// The five sections with their full titles, one of them selected.
    func testSidebar() {
        self.assertIPad("ipad_sidebar") {
            NavigationStack {
                MainSidebarView(selection: .constant(.kurse))
            }
            .frame(width: 320)
        }
    }

    /// Long titles are hyphenated beside their icon, not under it.
    func testSidebarLargestText() {
        self.assertIPad("ipad_sidebar_largest_text") {
            NavigationStack {
                MainSidebarView(selection: .constant(.kurse))
            }
            .frame(width: 320)
            .environment(\.dynamicTypeSize, .accessibility5)
        }
    }

    // MARK: - Helper

    private func assertIPad(
        _ name: String,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line,
        @ViewBuilder _ content: () -> some View
    ) {
        guard snapshotReferencesFitSystem(file: file, line: line) else { return }
        NSTimeZone.default = TimeZone(identifier: "UTC") ?? .gmt
        StudAppActiveColorScheme.apply(.aurora, increasedContrast: false)
        let preferences = UserDefaults(suiteName: "snapshot-tests") ?? .standard
        preferences.removePersistentDomain(forName: "snapshot-tests")
        let view = content()
            .environment(\.studAppPinnedNow, SnapshotFixtures.pinnedNow)
            .defaultAppStorage(preferences)
        let layouts: [(ViewImageConfig, String)] = [
            (.iPadPro11(.portrait), "portrait"), (.iPadPro11(.landscape), "landscape")
        ]
        for (config, orientation) in layouts {
            for (style, styleName) in [(UIUserInterfaceStyle.light, "light"), (.dark, "dark")] {
                assertSnapshot(
                    of: view,
                    as: .image(
                        precision: 0.999,
                        perceptualPrecision: 0.98,
                        layout: .device(config: config),
                        traits: UITraitCollection(userInterfaceStyle: style)
                    ),
                    named: "\(name)_\(orientation)_\(styleName)",
                    file: file,
                    testName: testName,
                    line: line
                )
            }
        }
    }
}
