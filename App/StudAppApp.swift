//
//  StudAppApp.swift
//  App
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  `@main` entry of the iOS app. Only scene setup and theme environment
//  injection live here; everything else (DI container, OAuth2, org
//  selection) is wired in ``AppDependencies``.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Main app. The bundle is `de.studapp2.open`.
@main
struct StudAppApp: App {
    /// User's own accessibility mode, independent of the system switches.
    @AppStorage(AccessibilityMode.storageKey) private var lowBarrierMode = false

    /// DI container for all app-wide services (`OrgDirectoryClient`,
    /// `AuthService`, `PersistenceController`, …).
    private let dependencies = AppDependencies.makeDefault()

    init() {
        // Apply the optional "App-Sprache folgt Stud.IP-Profil"
        // override **before** any SwiftUI body runs. Writes
        // `["<lang>"]` into the `AppleLanguages` UserDefaults key when
        // the user toggled the setting on AND a Stud.IP profile
        // language was stored on the previous /users/me sync. No-op
        // otherwise – the iOS system language stays in charge,
        // matching Apple HIG. The override only takes effect on the
        // *next* launch (Bundle.main.preferredLocalizations is cached
        // by the time we get here), so SettingsView shows a restart
        // hint when the toggle is flipped.
        AppLanguagePreference.applyOnLaunch()
        // Switch system TabBar + detail NavBar to the app's own
        // appearance before `body` renders.
        StudAppGlobalAppearance.apply()
        // BGTaskScheduler only accepts launch handlers registered before
        // the app finishes launching; the App initializer is the last point
        // a SwiftUI app controls that is early enough.
        self.dependencies.backgroundSyncService.register()
        BootTimeline.shared.event(BootPhase.appInitReturned)
    }

    var body: some Scene {
        WindowGroup {
            let _ = BootTimeline.shared.eventOnce(BootPhase.sceneFirstBodyEval)
            RootView(dependencies: self.dependencies)
                // System controls follow the active colour scheme.
                .tint(StudAppColor.accent)
                .environment(self.dependencies.colorSchemeProvider)
                .onChange(of: self.lowBarrierMode, initial: true) { _, enabled in
                    self.dependencies.colorSchemeProvider.setIncreasedContrast(enabled)
                }
                .environment(\.studAppAccessibilityMode, self.lowBarrierMode ? .lowBarrier : .standard)
                // Default font for any `Text()` that doesn't carry an
                // explicit `.font(...)` modifier. Picks up Lato Regular
                // (bundled via `Config/Info.plist` `UIAppFonts`) and
                // scales with Dynamic Type via the `relativeTo: .body`
                // hint inside `StudAppFont.body`.
                .environment(\.font, StudAppFont.body)
        }
    }
}
