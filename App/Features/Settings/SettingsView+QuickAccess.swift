//
//  SettingsView+QuickAccess.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The four settings pages with a one-line summary each, and below them the
//  quick access: first the institution's tiles, the ones needed most often
//  at the top, then the app's help topics, support and website.
//
//  The institution's support address is remote input and is validated by
//  `SupportEmailSanitizer` before it reaches the composer; its links are
//  https-validated and domain-allowlisted by `ExternalLinkSanitizer`.
//

import StudIpCore
import StudIpUI
import SwiftUI

extension SettingsView {
    // MARK: - Quick access

    var quickAccessSection: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            StudAppSectionHeading("feat.settings.quick.header")
                .padding(.horizontal, Spacing.xs)
            StudAppTileGrid {
                self.institutionTiles
                self.appTiles
            }
            Text("feat.settings.support.footer")
                .font(StudAppFont.caption)
                .foregroundStyle(StudAppColor.textSecondary)
                .padding(.horizontal, Spacing.xs)
        }
    }

    /// The institution's links and its support address, by how often they
    /// are likely to be needed.
    @ViewBuilder private var institutionTiles: some View {
        self.linkTiles(ExternalLinkType.quickAccessBeforeSupport)
        if let orgSupportEmail {
            self.quickTile(
                "feat.settings.quick.org_support",
                symbol: .systemImage("building.columns"),
                id: "org_support"
            ) {
                self.writeMail(
                    to: orgSupportEmail,
                    subject: String(localized: "feat.settings.support.hochschule.mail.subject")
                )
            }
        }
        self.linkTiles(ExternalLinkType.quickAccessAfterSupport)
    }

    /// The app's help topics, its own support and its website.
    @ViewBuilder private var appTiles: some View {
        self.quickTile("feat.settings.quick.help", symbol: .systemImage("questionmark.circle"), id: "help") {
            self.showsHelpOverview = true
        }
        // Questions about the app itself go to its maintainers, on every site.
        // VoiceOver reads the dot in "Stud.App" out loud; the label says
        // the name the way it is spoken.
        self.quickTile(
            "feat.settings.quick.app_support",
            a11yLabel: "feat.settings.quick.app_support.a11y",
            symbol: .systemImage("iphone.gen3"),
            id: "app_support"
        ) {
            self.writeMail(
                to: ProjectAttribution.current.supportEmail,
                subject: String(localized: "feat.settings.support.app.mail.subject")
            )
        }
        // Carries the marker that lets the site show its donation prompt.
        self.quickTile(
            "feat.settings.quick.app_website",
            a11yLabel: "feat.settings.quick.app_website.a11y",
            symbol: .systemImage("safari"),
            id: "app_website"
        ) {
            self.openExternalURL(ProjectAttribution.current.websiteFromApp(in: self.locale))
        }
    }

    /// The institution's own links of these types, in the order of `types`.
    private func linkTiles(_ types: [ExternalLinkType]) -> some View {
        ForEach(types.flatMap { type in self.hochschulLinks.filter { $0.type == type } }) { (link: ExternalLink) in
            self.quickTile(
                link.displayLabel,
                symbol: .systemImage(link.symbolName),
                id: "link.\(link.id)"
            ) {
                self.openExternalURL(link.url)
            }
        }
    }

    private func quickTile(
        _ title: LocalizedStringKey,
        a11yLabel: LocalizedStringKey? = nil,
        symbol: StudAppIconTileSource,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        self.quickTile(Text(title), a11yLabel: a11yLabel.map { Text($0) }, symbol: symbol, id: id, action: action)
    }

    private func quickTile(
        _ title: Text,
        a11yLabel: Text? = nil,
        symbol: StudAppIconTileSource,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            StudAppTargetTile(title: title, symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a11yLabel ?? title)
        .accessibilityIdentifier("settings.quick.\(id)")
    }

    /// Opens a new mail; without a mail app the system refuses `mailto:`
    /// silently, so the address is shown instead.
    private func writeMail(to address: String, subject: String) {
        guard let url = Self.mailtoURL(address: address, subject: subject) else { return }
        self.openExternalURL(url) { accepted in
            if !accepted { self.unreachableSupportAddress = address }
        }
    }

    /// Builds the composer URL. Subject goes through `URLQueryItem`, so a
    /// localized subject cannot break the URL structure.
    static func mailtoURL(address: String, subject: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [URLQueryItem(name: "subject", value: subject)]
        return components.url
    }

    // MARK: - Settings pages

    /// "Notifications on · Reminder 30 min before".
    private var notificationsSummary: Text {
        let news = NotificationSwitch(isChosen: self.notificationsEnabled, permission: self.notificationPermission)
        let reminders = NotificationSwitch(
            isChosen: self.sessionRemindersEnabled,
            permission: self.notificationPermission
        )
        // They are only looked for by the background refresh.
        let files = Text(news.isOn && self.backgroundSyncEnabled
            ? "feat.settings.notifications.summary.on"
            : "feat.settings.notifications.summary.off")
        guard reminders.isOn else { return files }
        let lead = SessionReminderLeadTime(storedMinutes: self.sessionReminderLeadMinutes)
        return files + Text(verbatim: " · ") + Text(NotificationSettingsView.leadKey(lead))
    }

    var settingsLinksSection: some View {
        StudAppSettingsGroup("tab.settings.title") {
            NavigationLink { AppearanceSettingsView() } label: {
                StudAppSettingsLinkLabel(
                    "feat.settings.appearance.header",
                    summary: Text(self.appearanceOverride.displayKey) + Text(verbatim: " · ")
                        + Text(LocalizedStringKey(AppearanceSettingsView.stringKey(self.schemes.active.id, "name"))),
                    symbol: .systemImage("circle.lefthalf.filled")
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.page.appearance")
            StudAppSettingsDivider()
            NavigationLink {
                NotificationSettingsView(
                    onRequestNotificationPermission: self.onRequestNotificationPermission,
                    onSessionRemindersChange: self.onSessionRemindersChange
                )
            } label: {
                StudAppSettingsLinkLabel(
                    "feat.settings.notifications.title",
                    summary: self.notificationsSummary,
                    symbol: .systemImage("bell")
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.page.notifications")
            StudAppSettingsDivider()
            NavigationLink {
                PrivacySettingsView(
                    onAnalyticsToggleChange: self.onAnalyticsToggleChange,
                    onSpotlightToggleChange: self.onSpotlightToggleChange,
                    institutionPrivacyURL: self.institutionPrivacyURL
                )
            } label: {
                StudAppSettingsLinkLabel(
                    "feat.settings.privacy.header",
                    summary: self.privacySummary,
                    symbol: .systemImage("hand.raised")
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.page.privacy")
            StudAppSettingsDivider()
            NavigationLink { LanguageSettingsView() } label: {
                StudAppSettingsLinkLabel(
                    "feat.settings.language.header",
                    summary: Text(self.followStudIpLanguage && self.studIpLanguage != nil
                        ? "feat.settings.language.summary.studip"
                        : "feat.settings.language.summary.system"),
                    symbol: .systemImage("globe")
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.page.language")
        }
    }

    /// Usage statistics while the switch is offered, else the iPhone search.
    private var privacySummary: Text {
        if Self.showsUsageStatistics {
            return Text(self.matomoOptIn
                ? "feat.settings.privacy.summary.statistics_on"
                : "feat.settings.privacy.summary.statistics_off")
        }
        return Text(self.spotlightEnabled
            ? "feat.settings.privacy.summary.search_on"
            : "feat.settings.privacy.summary.search_off")
    }

    private var appearanceOverride: AppColorSchemeOverride {
        AppColorSchemeOverride(rawValue: self.appearanceOverrideRaw) ?? .system
    }
}

extension ExternalLink {
    /// The label to render: the one from the directory as it is written, else
    /// a localized default for the link type.
    var displayLabel: Text {
        if let label, !label.isEmpty {
            return Text(verbatim: label)
        }
        return Text(self.type.defaultLabelKey)
    }

    /// The directory's symbol if this system knows it, else the type's.
    var symbolName: String {
        guard let icon, UIImage(systemName: icon) != nil else { return self.type.defaultSymbolName }
        return icon
    }
}

extension ExternalLinkType {
    /// Quick-access tiles above the institution's support: what students
    /// open throughout the semester.
    static let quickAccessBeforeSupport: [Self] = [.campusManagement, .library, .mensa]

    /// Quick-access tiles below the institution's support.
    static let quickAccessAfterSupport: [Self] = [.itHelp, .homepage, .privacyPolicy, .other]

    /// Localized default label, used when the org record omits one.
    var defaultLabelKey: LocalizedStringKey {
        switch self {
        case .campusManagement: "feat.settings.hochschule.link.campus_management"
        case .homepage: "feat.settings.hochschule.link.homepage"
        case .mensa: "feat.settings.hochschule.link.mensa"
        case .library: "feat.settings.hochschule.link.library"
        case .itHelp: "feat.settings.hochschule.link.it_help"
        case .privacyPolicy: "feat.settings.privacy.policy.institution_link"
        case .other: "feat.settings.hochschule.link.other"
        }
    }

    /// Default SF Symbol, used when the org record omits an icon.
    var defaultSymbolName: String {
        switch self {
        case .campusManagement: "graduationcap"
        case .homepage: "globe"
        case .mensa: "fork.knife"
        case .library: "books.vertical"
        case .itHelp: "lifepreserver"
        case .privacyPolicy: "lock.shield"
        case .other: "link"
        }
    }
}

extension View {
    /// Names the address when no app accepted a `mailto:` link.
    func noMailAppAlert(address: Binding<String?>) -> some View {
        self.alert(
            Text("feat.settings.support.no_mail.title"),
            isPresented: Binding(
                get: { address.wrappedValue != nil },
                set: { if !$0 { address.wrappedValue = nil } }
            ),
            presenting: address.wrappedValue
        ) { _ in
            Button("common.ok", role: .cancel) {}
        } message: { address in
            Text("feat.settings.support.no_mail.message \(address)")
        }
    }
}
