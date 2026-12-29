//
//  SettingsSubpages.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The settings subpages besides "Appearance": notifications and refresh,
//  privacy, app language. Each keeps its own stored switches; actions that
//  need the app's services come in as closures from the tab shell.
//

import AVFoundation
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI
import UserNotifications

/// Form chrome shared by the subpages.
private struct SettingsSubpage<Content: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) { self.content() }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.m)
        }
        .background(StudAppColor.background)
        .studAppPushedNavBar(title: self.title, backTitle: "tab.settings.title")
    }
}

/// A switch with a second line that says what it does.
private struct SettingsToggle: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: self.$isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(self.title).font(StudAppFont.body)
                Text(self.subtitle)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Spacing.xs)
    }
}

// MARK: - Notifications and refresh

struct NotificationSettingsView: View {
    /// Asks for (or gives back) the system permission; returns the state
    /// that actually holds, so a refused permission turns the switch off.
    var onRequestNotificationPermission: ((_ desired: Bool) async -> Bool)?
    /// Renews the reminders before sessions; returns whether they are active.
    var onSessionRemindersChange: (() async -> Bool)?

    @AppStorage(BackgroundSyncSettings.Key.backgroundSyncEnabled) private var backgroundSyncEnabled = true
    @AppStorage(BackgroundSyncSettings.Key.notificationsEnabled) private var notificationsEnabled = false
    @AppStorage(SessionReminders.Key.enabled) private var remindersEnabled = false
    @AppStorage(SessionReminders.Key.leadMinutes) private var leadMinutes = SessionReminders.defaultLeadMinutes
    @State private var notificationsRefused = false
    @State private var remindersRefused = false
    /// What iOS allows; `nil` until read and while a request is under way.
    @State private var permission: PermissionState?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// "30 minutes before" – also used for the summary on the settings page.
    static func leadKey(_ lead: SessionReminderLeadTime) -> LocalizedStringKey {
        // Built as a plain string first: interpolating inside the key's own
        // initialiser would turn the number into a format argument.
        let key = "feat.settings.reminders.lead." + String(lead.rawValue)
        return LocalizedStringKey(key)
    }

    var body: some View {
        SettingsSubpage(title: "feat.settings.notifications.title") {
            StudAppSettingsGroup("feat.settings.sync.header", footer: "feat.settings.sync.footer") {
                SettingsToggle(
                    title: "feat.settings.sync.background.title",
                    subtitle: "feat.settings.sync.background.subtitle",
                    isOn: self.$backgroundSyncEnabled
                )
                .accessibilityHint("feat.settings.sync.background.a11y_hint")
                StudAppSettingsDivider()
                SettingsToggle(
                    title: "feat.settings.sync.notifications.title",
                    subtitle: "feat.settings.sync.notifications.subtitle",
                    isOn: Binding(get: { self.notifications.isOn }, set: self.setNotifications)
                )
                .disabled(!self.backgroundSyncEnabled)
                .accessibilityHint("feat.settings.sync.notifications.a11y_hint")
                if self.notificationsRefused || self.notifications.isBlocked { self.refusedNote }
            }

            StudAppSettingsGroup("feat.settings.reminders.header", footer: "feat.settings.reminders.footer") {
                SettingsToggle(
                    title: "feat.settings.reminders.toggle.title",
                    subtitle: "feat.settings.reminders.toggle.subtitle",
                    isOn: Binding(get: { self.reminders.isOn }, set: self.setReminders)
                )
                .accessibilityIdentifier("settings.toggle.reminders")
                if self.reminders.isOn {
                    StudAppSettingsDivider()
                    self.leadTimeRow
                }
                if self.remindersRefused || self.reminders.isBlocked { self.refusedNote }
            }
        }
        .task(id: self.scenePhase) {
            // Read again on the way back from the iOS Settings app.
            guard self.scenePhase == .active else { return }
            await self.readPermission()
        }
    }

    private var notifications: NotificationSwitch {
        NotificationSwitch(isChosen: self.notificationsEnabled, permission: self.permission)
    }

    private var reminders: NotificationSwitch {
        NotificationSwitch(isChosen: self.remindersEnabled, permission: self.permission)
    }

    private func readPermission() async {
        let current = await PermissionState.notifications()
        self.permission = current
        guard current == .allowed else { return }
        self.notificationsRefused = false
        self.remindersRefused = false
    }

    private func setNotifications(_ desired: Bool) {
        self.notificationsEnabled = desired
        self.notificationsRefused = false
        guard let onRequestNotificationPermission else { return }
        if desired { self.permission = nil }
        Task {
            let effective = await onRequestNotificationPermission(desired)
            // A refused permission must not look like a success.
            if desired, effective == false {
                self.notificationsEnabled = false
                self.notificationsRefused = true
            }
            await self.readPermission()
        }
    }

    private func setReminders(_ desired: Bool) {
        self.remindersEnabled = desired
        self.remindersRefused = false
        if desired { self.permission = nil }
        self.applyReminders()
    }

    /// Why a switch went back to off: the system permission is missing.
    private var refusedNote: some View {
        Text("feat.settings.reminders.refused")
            .font(StudAppFont.footnote)
            .foregroundStyle(StudAppColor.dangerOnSurface)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, Spacing.xs)
    }

    private var leadTimeRow: some View {
        let picker = Picker(selection: self.$leadMinutes) {
            ForEach(SessionReminderLeadTime.allCases, id: \.self) { lead in
                Text(Self.leadKey(lead)).tag(lead.rawValue)
            }
        } label: {
            Text("feat.settings.reminders.lead.title")
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .tint(StudAppColor.accentOnSoft)
        .onChange(of: self.leadMinutes) { _, _ in self.applyReminders() }
        .accessibilityIdentifier("settings.reminders.lead")
        let layout = self.dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(spacing: Spacing.s))
        return layout {
            Text("feat.settings.reminders.lead.title").font(StudAppFont.body)
            if self.dynamicTypeSize.isAccessibilitySize {
                picker
            } else {
                Spacer(minLength: 0)
                // The choice is short; at standard sizes it keeps one line.
                picker.fixedSize()
            }
        }
        .frame(minHeight: HitTarget.minimum)
    }

    private func applyReminders() {
        guard let onSessionRemindersChange else { return }
        let desired = self.remindersEnabled
        Task {
            let active = await onSessionRemindersChange()
            // A refused permission must not look like a success.
            if desired, active == false {
                self.remindersEnabled = false
                self.remindersRefused = true
            }
            await self.readPermission()
        }
    }
}

// MARK: - Privacy

struct PrivacySettingsView: View {
    var onAnalyticsToggleChange: ((Bool) -> Void)?
    var onSpotlightToggleChange: ((Bool) -> Void)?
    /// The institution's own privacy policy, linked below the app's.
    var institutionPrivacyURL: URL?

    @AppStorage("analytics.matomo.enabled") private var matomoOptIn = false
    @AppStorage(SpotlightPreference.key) private var spotlightEnabled = true
    @State private var notificationStatus: PermissionState?
    @State private var cameraStatus: PermissionState?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SettingsSubpage(title: "feat.settings.privacy.header") {
            if SettingsView.showsUsageStatistics {
                StudAppSettingsGroup("feat.settings.privacy.statistics.header") {
                    SettingsToggle(
                        title: "feat.settings.privacy.matomo.title",
                        subtitle: "feat.settings.privacy.matomo.subtitle",
                        isOn: self.$matomoOptIn
                    )
                    .onChange(of: self.matomoOptIn) { _, newValue in self.onAnalyticsToggleChange?(newValue) }
                    .accessibilityHint("feat.settings.privacy.matomo.a11y_hint")
                }
            }

            StudAppSettingsGroup("feat.settings.privacy.device.header", footer: "feat.settings.privacy.device.footer") {
                SettingsToggle(
                    title: "feat.settings.privacy.spotlight.title",
                    subtitle: "feat.settings.privacy.spotlight.subtitle",
                    isOn: self.$spotlightEnabled
                )
                .onChange(of: self.spotlightEnabled) { _, newValue in self.onSpotlightToggleChange?(newValue) }
                .accessibilityIdentifier("settings.toggle.spotlight")
            }

            StudAppSettingsGroup(
                "feat.settings.privacy.permissions.header",
                footer: "feat.settings.privacy.permissions.footer"
            ) {
                self.permissionRow(
                    "feat.settings.privacy.permission.notifications.title",
                    subtitle: "feat.settings.privacy.permission.notifications.subtitle",
                    state: self.notificationStatus
                )
                StudAppSettingsDivider()
                self.permissionRow(
                    "feat.settings.privacy.permission.camera.title",
                    subtitle: "feat.settings.privacy.permission.camera.subtitle",
                    state: self.cameraStatus
                )
                StudAppSettingsDivider()
                SystemSettingsLinkRow("feat.settings.privacy.permissions.open_system")
                    .accessibilityIdentifier("settings.permissions.open_system")
            }

            StudAppSettingsGroup {
                NavigationLink {
                    PrivacyPolicyView(institutionPrivacyURL: self.institutionPrivacyURL)
                } label: {
                    StudAppSettingsLinkLabel("feat.settings.legal.privacy.link", symbol: .systemImage("lock.shield"))
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: self.scenePhase) {
            // Read again on the way back from the iOS Settings app.
            guard self.scenePhase == .active else { return }
            self.notificationStatus = await PermissionState.notifications()
            self.cameraStatus = PermissionState.camera()
        }
    }

    private func permissionRow(
        _ title: LocalizedStringKey,
        subtitle: LocalizedStringKey,
        state: PermissionState?
    ) -> some View {
        HStack(spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(StudAppFont.body)
                Text(subtitle)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            Spacer(minLength: Spacing.s)
            if let state {
                Text(state.label)
                    .font(StudAppFont.footnote.weight(.semibold))
                    .foregroundStyle(StudAppColor.textSecondary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: HitTarget.minimum)
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}

/// A switch for something that posts notifications: the stored choice next
/// to what iOS allows, which can be withdrawn at any time in the iOS Settings
/// app. The choice stays stored and counts again once iOS allows it.
struct NotificationSwitch: Equatable {
    let isChosen: Bool
    /// `nil` while unknown: the switch then shows the choice.
    let permission: PermissionState?

    var isOn: Bool {
        self.isChosen && (self.permission ?? .allowed) == .allowed
    }

    /// Chosen, but iOS does not let the app notify.
    var isBlocked: Bool {
        self.isChosen && self.permission == .denied
    }
}

/// What the system answered for a permission the app may ask for.
enum PermissionState: Equatable {
    case allowed
    case denied
    case notAsked

    var label: LocalizedStringKey {
        switch self {
        case .allowed: "feat.settings.privacy.permission.allowed"
        case .denied: "feat.settings.privacy.permission.denied"
        case .notAsked: "feat.settings.privacy.permission.not_asked"
        }
    }

    static func notifications() async -> PermissionState {
        // A new simulator has never been asked, which hides the lead-time row.
        if UITestMode.isSeededSession { return .allowed }
        return switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        default: .notAsked
        }
    }

    static func camera() -> PermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: .allowed
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }
}

// MARK: - App language

struct LanguageSettingsView: View {
    /// Language the running app shows, as a bundle localization code.
    var currentLanguageCode: String? = AppLanguageDisplay.currentCode()

    /// Takes effect on the next launch, when `StudAppApp` sets the language.
    @AppStorage(AppLanguagePreference.followKey) private var followStudIpLanguage = false
    @AppStorage(AppLanguagePreference.resolvedKey) private var studIpLanguage: String?

    var body: some View {
        SettingsSubpage(title: "feat.settings.language.header") {
            StudAppSettingsGroup(footer: self.footer) {
                if let name = AppLanguageDisplay.name(forCode: self.currentLanguageCode) {
                    HStack(spacing: Spacing.s) {
                        Text("feat.settings.language.current.title")
                            .font(StudAppFont.body)
                        Spacer(minLength: Spacing.s)
                        Text(verbatim: name)
                            .font(StudAppFont.footnote.weight(.semibold))
                            .foregroundStyle(StudAppColor.textSecondary)
                    }
                    .frame(minHeight: HitTarget.minimum)
                    .padding(.vertical, Spacing.xs)
                    .accessibilityElement(children: .combine)
                    StudAppSettingsDivider()
                }
                // The iOS per-app language is the app's language choice. While
                // the Stud.IP language is followed it would be overwritten on
                // the next launch, so the way there is closed meanwhile.
                SystemSettingsLinkRow("feat.settings.language.open_system")
                    .disabled(self.followStudIpLanguage && self.studIpLanguage != nil)
                    .accessibilityIdentifier("settings.language.open_system")
                StudAppSettingsDivider()
                SettingsToggle(
                    title: "feat.settings.language.follow_studip.title",
                    subtitle: "feat.settings.language.follow_studip.subtitle",
                    isOn: self.$followStudIpLanguage
                )
                .accessibilityHint("feat.settings.language.follow_studip.a11y_hint")
            }
        }
    }

    /// Explains why the way to the iOS language is closed while it is.
    private var footer: LocalizedStringKey {
        guard self.followStudIpLanguage else { return "feat.settings.language.footer" }
        return self.studIpLanguage == nil
            ? "feat.settings.language.footer.unknown" : "feat.settings.language.footer.follow"
    }
}

/// Names the language the app currently shows.
enum AppLanguageDisplay {
    /// The localization the bundle picked at launch (`de`, `en`).
    static func currentCode(bundle: Bundle = .main) -> String? {
        bundle.preferredLocalizations.first
    }

    /// The language's own name ("Deutsch", "English"), as Android lists it;
    /// `nil` for a missing or unknown code.
    static func name(forCode code: String?) -> String? {
        guard let code, code.isEmpty == false, code != "Base" else { return nil }
        let locale = Locale(identifier: code)
        guard let name = locale.localizedString(forLanguageCode: code) else { return nil }
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }
}
