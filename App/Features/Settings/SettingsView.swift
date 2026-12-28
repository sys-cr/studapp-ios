//
//  SettingsView.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Settings: profile, quick access (help, support, institution links),
//  the four settings pages (appearance, notifications and refresh,
//  privacy, app language), legal and data (privacy policy, imprint,
//  accessibility, GDPR export, "Delete all local data"), account, about.
//
//  Constraints:
//    - Logout = token clear + SessionState clear
//    - GDPR Art. 17, "Delete all data" as an app function
//    - No trackers and no usage statistics; the opt-in stays hidden
//    - VoiceOver, hit targets >= 44 pt
//    - All strings via `Localizable.xcstrings`
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct SettingsView: View {
    /// Fires when the logout flow is complete (token gone,
    /// SessionState cleared) – the session model then switches
    /// the app state to `.needsLogin` and shows the org picker again.
    let onLogoutCompleted: () -> Void

    /// Async logout handler from the caller. Separation of action and
    /// effect: the view knows no `AuthService`/`SessionStateRepository`
    /// directly, but calls a closure on the MainTabView, which holds
    /// the DI container.
    let performLogout: () async -> Void

    /// Async hard-reset handler from the caller – equivalent to
    /// `performLogout` **plus** tenant cache clear (all domain repos +
    /// local file cache). GDPR Art. 17.
    var performHardReset: (() async -> Void)?

    /// Called when the user flips the Matomo opt-in toggle. The caller
    /// (`RootView`) forwards the new value to
    /// `dependencies.matomoClient.setEnabled(_:)` so telemetry reacts
    /// immediately and not only on next app start.
    var onAnalyticsToggleChange: ((Bool) -> Void)?

    /// Called when the iPhone-search switch flips; the shell empties or
    /// rebuilds the app's Spotlight index.
    var onSpotlightToggleChange: ((Bool) -> Void)?

    /// Profile card supplied by the tab shell. Optional so SettingsView can
    /// still be shown in previews without repo wiring.
    var profileCard: AnyView?

    /// GDPR data exporter (Art. 15 + 20). Optional so previews
    /// work without the repository stack. In production it is injected
    /// from `RootView` via `AppDependencies`.
    var dsgvoExporter: DSGVODataExporter?

    /// Active `orgId` for the export. The caller (`MainTabView`) passes
    /// it through from the `SessionState` snapshot. `nil` -> export
    /// button is disabled.
    var currentOrgId: String?

    /// Already-sanitized institution links for the "Meine Hochschule"
    /// section. The caller (`MainTabView`) resolves the current
    /// `Organization`, runs `ExternalLinkSanitizer`, and passes the
    /// surviving links here. Empty -> the section is hidden.
    var hochschulLinks: [ExternalLink] = []

    /// Validated support address of the institution's e-learning / Stud.IP
    /// service, passed through from the org record by `MainTabView`.
    /// `nil` -> no tile for the institution's support.
    var orgSupportEmail: String?

    /// The institution's privacy policy from its org record; `nil` hides the
    /// link on the privacy screen.
    var institutionPrivacyURL: URL?

    @State var isLoggingOut = false
    @State var isResetting = false
    @State var isExportingData = false
    /// PDF export progress in `0...1`; `nil` while no PDF is rendering.
    @State var exportProgress: Double?
    @State var showLogoutConfirm = false
    @State var showSwitchOrgConfirm = false
    @State var showHardResetConfirm = false
    /// Support address whose `mailto:` link no app accepted (no mail app set
    /// up); drives the hint that names the address.
    @State var unreachableSupportAddress: String?

    /// Opens external institution links (campus management, homepage …)
    /// in the system browser / in-app web bridge.
    @Environment(\.openURL) var openExternalURL

    /// App language, for the website's donation prompt.
    @Environment(\.locale) var locale

    /// When non-`nil`, the sheet shows the share UI with the temp
    /// file. `Identifiable` wrapper so `.sheet(item:)` re-triggers per
    /// export.
    @State var dsgvoExportFile: ExportableFile?

    /// Translation key of the last export error (alert).
    @State var dsgvoExportErrorKey: String?

    /// Matomo opt-in – default `false` (privacy by design). Persisted in
    /// `UserDefaults` keyed `analytics.matomo.enabled` (single flag,
    /// app-wide, not per org – telemetry identities are anonymous).
    @AppStorage("analytics.matomo.enabled") var matomoOptIn: Bool = false

    /// Whether the usage-statistics opt-in is shown. The app has no
    /// statistics: the wired client sends nothing and no Matomo target is
    /// read from the site's Discovery.
    static let showsUsageStatistics = false

    /// App-level light/dark override, for the summary.
    @AppStorage(AppColorSchemeOverride.storageKey)
    var appearanceOverrideRaw: String = AppColorSchemeOverride.system.rawValue

    /// Colour schemes, for the appearance summary.
    @Environment(ColorSchemeProvider.self) var schemes

    /// Help topic list, from the quick access.
    @State var showsHelpOverview = false

    /// iPhone search switch, for the privacy summary.
    @AppStorage(SpotlightPreference.key) var spotlightEnabled = true

    /// App language follows the Stud.IP profile, for the summary.
    @AppStorage(AppLanguagePreference.followKey)
    var followStudIpLanguage: Bool = false

    /// The language of the Stud.IP profile; `nil` while none is known.
    @AppStorage(AppLanguagePreference.resolvedKey) var studIpLanguage: String?

    /// Notifications switch, for the summary; the switch itself lives on
    /// the notifications page.
    @AppStorage(BackgroundSyncSettings.Key.notificationsEnabled)
    var notificationsEnabled: Bool = false

    /// What iOS allows, for the summary; read whenever the page appears.
    @State var notificationPermission: PermissionState?
    @Environment(\.scenePhase) var scenePhase

    /// Driver closure for the notifications toggle. `desired == true`
    /// means the user just turned the toggle on – the host requests
    /// the OS permission for local notifications. Returns the
    /// effective new state (`false` after OFF, or after denied
    /// permission); the UI mirrors a denied permission back into the
    /// toggle.
    var onRequestNotificationPermission: ((_ desired: Bool) async -> Bool)?

    /// Renews the reminders before sessions after their switch or lead
    /// time changed. Returns whether reminders are active – `false` when
    /// the system permission is missing.
    var onSessionRemindersChange: (() async -> Bool)?

    /// Reminder switch and lead time, for the summary.
    @AppStorage(SessionReminders.Key.enabled) var sessionRemindersEnabled = false
    @AppStorage(SessionReminders.Key.leadMinutes) var sessionReminderLeadMinutes = SessionReminders.defaultLeadMinutes

    /// Low-barrier mode and background refresh. Their switches live on
    /// their own pages; they are read here for the data export, which
    /// has to name every choice the person made.
    @AppStorage(AccessibilityMode.storageKey) var lowBarrierMode = false
    @AppStorage(BackgroundSyncSettings.Key.backgroundSyncEnabled) var backgroundSyncEnabled = true

    /// The courses this device is waiting for a place in, for the data
    /// export. Injected from `MainTabView`; `nil` in previews.
    var pendingEnrolmentStore: PendingEnrolmentStore?

    /// The institution's logo for the account row, and the loader that
    /// fetches it from the instance's host. Without either the row keeps
    /// the generic institution symbol.
    var institutionLogo: InstitutionLogoSource?
    var logoLoader: RemoteImageLoader?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if let profileCard {
                    profileCard
                }
                self.settingsLinksSection
                self.quickAccessSection
                self.legalSection
                self.accountSection
                self.aboutSection
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
            // Caps the form to a readable width and centers it on the iPad,
            // where this cover spans the full window; a no-op on the iPhone.
            .readableContentWidth()
        }
        .background(StudAppColor.background)
        .task(id: self.scenePhase) {
            guard self.scenePhase == .active else { return }
            self.notificationPermission = await PermissionState.notifications()
        }
        .navigationDestination(isPresented: self.$showsHelpOverview) { HelpOverviewView() }
        // No mail app: name the support address instead.
        .noMailAppAlert(address: self.$unreachableSupportAddress)
        // Logout confirmation
        .confirmationDialog(
            Text("feat.settings.logout.confirm.title"),
            isPresented: self.$showLogoutConfirm,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                Task { await self.runLogout() }
            } label: {
                Text("feat.settings.logout.confirm.confirm")
            }
            Button(role: .cancel) {} label: {
                Text("feat.settings.logout.confirm.cancel")
            }
        } message: {
            Text("feat.settings.logout.confirm.message")
        }
        // Switch-organization confirmation
        .confirmationDialog(
            Text("feat.settings.switch_org.confirm.title"),
            isPresented: self.$showSwitchOrgConfirm,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                Task { await self.runLogout() }
            } label: {
                Text("feat.settings.switch_org.confirm.confirm")
            }
            Button(role: .cancel) {} label: {
                Text("feat.settings.switch_org.confirm.cancel")
            }
        } message: {
            Text("feat.settings.switch_org.confirm.message")
        }
        // Hard-reset confirmation (GDPR Art. 17)
        .confirmationDialog(
            Text("feat.settings.hard_reset.confirm.title"),
            isPresented: self.$showHardResetConfirm,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                Task { await self.runHardReset() }
            } label: {
                Text("feat.settings.hard_reset.confirm.confirm")
            }
            Button(role: .cancel) {} label: {
                Text("feat.settings.hard_reset.confirm.cancel")
            }
        } message: {
            Text("feat.settings.hard_reset.confirm.message")
        }
        // GDPR export result sheet (share UI with temp file URL).
        // Uses `FileShareSheet` (shell-shared) with an explicit PDF UTI
        // + subject – silences OS-log phantom errors from the
        // `com.apple.ShareSheet` subsystem.
        .exportShareSheet(item: self.$dsgvoExportFile, url: \.url) { file in
            FileShareSheet(
                url: file.url,
                subject: String(localized: "feat.settings.data.dsgvo_export.share_subject")
            )
            .presentationDetents([.medium, .large])
        }
        // Export error alert.
        .alert(
            Text("feat.settings.data.dsgvo_export.error.title"),
            isPresented: .init(
                get: { self.dsgvoExportErrorKey != nil },
                set: { if !$0 { self.dsgvoExportErrorKey = nil } } // reason: logical NOT on Bool
            ),
            actions: {
                Button("common.ok", role: .cancel) {
                    self.dsgvoExportErrorKey = nil
                }
            },
            message: {
                Text(LocalizedStringKey(self.dsgvoExportErrorKey ?? "feat.settings.data.dsgvo_export.error.generic"))
            }
        )
    }

    // MARK: - Actions

    @MainActor
    func runLogout() async {
        self.isLoggingOut = true
        await self.performLogout()
        self.isLoggingOut = false
        self.onLogoutCompleted()
    }

    @MainActor
    func runHardReset() async {
        guard let performHardReset else { return }
        self.isResetting = true
        await performHardReset()
        self.isResetting = false
        self.onLogoutCompleted()
    }

    /// GDPR data export: PDF (Art. 15, human-readable) or JSON (Art. 20,
    /// portable). Writes a temporary file and opens the share sheet via
    /// `dsgvoExportFile`.
    @MainActor
    func runDSGVOExport(format: ExportFormat) async {
        guard let dsgvoExporter, let currentOrgId else { return }
        guard !self.isExportingData else { return }
        self.isExportingData = true
        defer {
            isExportingData = false
            exportProgress = nil
        }

        let appSettings = ExportedAppSettings(
            matomoOptIn: self.matomoOptIn,
            appearance: self.appearanceOverrideRaw,
            colorSchemeId: self.schemes.selectedID,
            lowBarrierMode: self.lowBarrierMode,
            deviceSearchEnabled: self.spotlightEnabled,
            followStudIpLanguage: self.followStudIpLanguage,
            notificationsEnabled: self.notificationsEnabled,
            backgroundSyncEnabled: self.backgroundSyncEnabled,
            sessionRemindersEnabled: self.sessionRemindersEnabled,
            sessionReminderLeadMinutes: self.sessionReminderLeadMinutes,
            pinnedCourseIds: PinnedCoursesRepository.shared.pinned()
        )
        let pendingEnrolments = self.pendingEnrolmentStore?.load(forOrgId: currentOrgId) ?? []
        let hiddenAuthors = HiddenAuthorsStore.all(forOrgId: currentOrgId).map {
            ExportedHiddenAuthor(id: $0.id, name: $0.name, hiddenAt: $0.hiddenAt)
        }

        let epoch = SessionEpoch.shared.current
        do {
            let bundle = try await dsgvoExporter.exportBundle(
                forOrgId: currentOrgId,
                appSettings: appSettings,
                pendingEnrolments: pendingEnrolments,
                hiddenAuthors: hiddenAuthors
            )
            let url = try await DSGVOExportFileWriter.makeFile(
                bundle: bundle,
                format: format,
                orgId: currentOrgId,
                epoch: epoch,
                onProgress: { self.exportProgress = $0 }
            )
            self.dsgvoExportFile = ExportableFile(url: url)
        } catch {
            self.dsgvoExportErrorKey = "feat.settings.data.dsgvo_export.error.generic"
        }
    }

    // MARK: - App version

    static let appVersionString: String = {
        let info = Bundle.main.infoDictionary
        let short = (info?["CFBundleShortVersionString"] as? String) ?? "0.0"
        let build = (info?["CFBundleVersion"] as? String) ?? "0"
        return "\(short) (\(build))"
    }()
}

// MARK: - GDPR export helpers

/// Wrapper so `.sheet(item:)` can react to a `URL`.
/// `URL` itself is not `Identifiable` (`hashValue` is not enough for
/// the pattern, because multiple exports can share the same path). We
/// generate a fresh `UUID` for every export so the sheet re-triggers
/// even with a constant filename.
struct ExportableFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

#if DEBUG
    #Preview("Settings – Light") {
        NavigationStack {
            SettingsView(
                onLogoutCompleted: {},
                performLogout: {},
                performHardReset: {}
            )
            .navigationTitle(Text("tab.settings.title"))
        }
        .environment(ColorSchemeProvider())
    }

    #Preview("Settings – Dark") {
        NavigationStack {
            SettingsView(
                onLogoutCompleted: {},
                performLogout: {},
                performHardReset: {}
            )
            .navigationTitle(Text("tab.settings.title"))
        }
        .environment(ColorSchemeProvider())
        .preferredColorScheme(.dark)
    }
#endif
