//
//  RootView.swift
//  App
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Top-level router of the app. Switches between ``LoginRootView`` and
//  ``MainTabView`` based on ``AppSessionModel``, and hosts the privacy
//  overlay for the app-switcher snapshot.
//

import CoreSpotlight
import StudIpCore
import StudIpUI
import SwiftUI

struct RootView: View {
    let dependencies: AppDependencies

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion

    @State private var session: AppSessionModel

    /// App-level light/dark override from Settings; `.system` follows the
    /// device. Applied here so it covers every tab, sheet and pushed detail.
    @AppStorage(AppColorSchemeOverride.storageKey)
    private var appearanceOverrideRaw: String = AppColorSchemeOverride.system.rawValue

    /// Covers the app as soon as the scene leaves `.active`, so the
    /// multitasking snapshot shows no inbox, course list or file.
    @State private var showPrivacyOverlay: Bool = false

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self._session = State(initialValue: AppSessionModel(dependencies: dependencies))
    }

    private var preferredColorScheme: ColorScheme? {
        AppColorSchemeOverride(rawValue: self.appearanceOverrideRaw)?
            .preferredColorScheme
    }

    var body: some View {
        let _ = BootTimeline.shared.eventOnce(BootPhase.rootFirstBodyEval)
        Group {
            switch self.session.state {
            case .booting:
                // Very short initial state. Cold-start check runs in `.task`.
                Color(UIColor.systemBackground)
                    .ignoresSafeArea()

            case .needsLogin:
                if let loginViewModel = self.session.loginViewModel {
                    LoginRootView(
                        viewModel: loginViewModel,
                        onCompleteLogin: { Task { await self.session.completeLogin() } },
                        logoLoader: self.dependencies.remoteImageLoader
                    )
                } else {
                    Color(UIColor.systemBackground).ignoresSafeArea()
                }

            case .loggedIn:
                self.signedInContent

            case let .storeUnavailable(model):
                StoreRecoveryView(model: model)
            }
        }
        // Outside the bootstrap states so the login path is covered too;
        // a window of its own, so open sheets are covered as well.
        .privacyShield(isActive: self.showPrivacyOverlay)
        .preferredColorScheme(self.preferredColorScheme)
        .onChange(of: self.reduceMotion, initial: true) { _, newValue in
            self.session.reduceMotion = newValue
        }
        .task {
            BootTimeline.shared.eventOnce(BootPhase.rootTaskStart)
            await self.session.bootstrap()
        }
        // Connect links (`de.studapp2.open:/connect?host=…`). The OAuth
        // callback never arrives here while the browser sign-in runs.
        .onOpenURL { url in self.session.handleOpenURL(url) }
        // Spotlight results and the activity types the detail screens
        // advertise for Handoff. Received here because the tabs do not exist
        // yet when such an activity launches the app.
        .onContinueUserActivity(CSSearchableItemActionType, perform: self.session.continueActivity)
        .onContinueUserActivity(HandoffCategory.course.rawValue, perform: self.session.continueActivity)
        .onContinueUserActivity(HandoffCategory.announcement.rawValue, perform: self.session.continueActivity)
        .onContinueUserActivity(HandoffCategory.event.rawValue, perform: self.session.continueActivity)
        .onContinueUserActivity(HandoffCategory.file.rawValue, perform: self.session.continueActivity)
        .alert(
            "connect.already_connected.title",
            isPresented: self.linkWhileSignedInBinding,
            presenting: self.session.linkWhileSignedIn
        ) { _ in
            Button("common.ok", role: .cancel) {}
        } message: { _ in
            Text("connect.already_connected.message")
        }
        .onChange(of: self.scenePhase) { _, newPhase in
            // Synchronous: between `.inactive` and the snapshot there are
            // only a few milliseconds.
            switch newPhase {
            case .inactive, .background:
                self.showPrivacyOverlay = true
            case .active:
                self.showPrivacyOverlay = false
            @unknown default:
                self.showPrivacyOverlay = false
            }
            switch newPhase {
            case .active: self.session.sceneDidBecomeActive()
            case .background: self.session.sceneDidEnterBackground()
            default: break
            }
        }
    }

    private var linkWhileSignedInBinding: Binding<Bool> {
        Binding(
            get: { self.session.linkWhileSignedIn != nil },
            set: { if $0 == false { self.session.linkWhileSignedIn = nil } }
        )
    }

    // MARK: - Signed-in content

    /// Tab shell of the signed-in session.
    private var signedInContent: some View {
        MainTabView(
            dependencies: self.dependencies,
            orgSnapshotRefreshToken: self.session.orgSnapshotRefreshToken,
            continuedActivity: self.session.continuedActivity,
            onContinuedActivityHandled: { self.session.continuedActivityHandled() },
            onLogout: { await self.session.logout() },
            onHardReset: { await self.session.hardReset() }
        )
    }
}

// MARK: - Tab identity

/// Tabs of ``MainTabView``, in bar order:
/// Overview (= Home) · Schedule · Files · Messages · Courses.
/// Settings are not a tab; they open full-screen from the header menu.
enum AppTab: Int, Hashable, CaseIterable {
    case home, termine, dateien, nachrichten, kurse

    /// Label in the tab bar. The long German course title is shortened in
    /// the bar; at accessibility sizes the bar shows the label only enlarged
    /// on a long press, where the full word fits.
    func label(accessibilitySize: Bool) -> Label<Text, Image> {
        let title: LocalizedStringResource = self == .kurse && accessibilitySize == false
            ? "tab.courses.short" : self.accessibilityTitle
        return Label { Text(title) } icon: { Image.studApp(self.symbol, pointSize: Self.iconSize) }
    }

    private var symbol: StudAppSymbol {
        switch self {
        case .home: .home
        case .termine: .schedule
        case .dateien: .files
        case .nachrichten: .mail
        case .kurse: .seminar
        }
    }

    /// Label in the sidebar, which has room for the full title. The largest
    /// text sizes do not: there a long title is hyphenated beside the icon.
    @ViewBuilder
    func sidebarLabel(accessibilitySize: Bool, isSelected: Bool) -> some View {
        let icon = Image.studApp(self.symbol, pointSize: Self.iconSize)
        if accessibilitySize {
            HStack(spacing: Spacing.m) {
                icon.accessibilityHidden(true)
                StudAppHyphenatedText(
                    String(localized: self.accessibilityTitle),
                    size: 17,
                    weight: isSelected ? .semibold : .regular,
                    relativeTo: .body
                )
            }
        } else {
            Label { Text(self.accessibilityTitle) } icon: { icon }
        }
    }

    /// Full tab name for VoiceOver; the bar may show a shortened one.
    var accessibilityTitle: LocalizedStringResource {
        switch self {
        case .home: "tab.home.title"
        case .termine: "tab.schedule.title"
        case .dateien: "tab.files.title"
        case .nachrichten: "tab.messages.title"
        case .kurse: "tab.courses.title"
        }
    }

    /// Glyph size in the tab bar, matching the system's tab symbols.
    private static let iconSize: CGFloat = 25
}

// MARK: - Previews

#Preview("Tab-Bar – Light") {
    RootView(dependencies: AppDependencies.makeDefault())
        .preferredColorScheme(.light)
}

#Preview("Tab-Bar – Dark") {
    RootView(dependencies: AppDependencies.makeDefault())
        .preferredColorScheme(.dark)
}

#Preview("Tab-Bar – Dynamic Type XXL") {
    RootView(dependencies: AppDependencies.makeDefault())
        .environment(\.dynamicTypeSize, .accessibility3)
}
