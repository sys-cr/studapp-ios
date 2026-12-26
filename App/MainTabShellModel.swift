// MainTabShellModel.swift
// App
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Session-derived presentation state of the tab shell, extracted from
// ``MainTabView`` so the shell view stays thin: the org id, avatar initials,
// "Meine Hochschule" links and mensa provider – plus their resolution from the
// session + profile and the Matomo dimension setup. The pure sub-logic it
// calls (``OrgSnapshotPresentation``) lives and is unit-tested in StudIpCore.

import Foundation
import StudIpCore
import StudIpPlatform

@Observable
@MainActor
final class MainTabShellModel {
    /// The sign-in this shell shows. It exists from the sign-in or app start
    /// to the sign-out.
    private let session: SessionEpoch.Token

    init(sessionEpoch: SessionEpoch = .shared) {
        self.session = sessionEpoch.current
    }

    /// Active org ID, for the DSGVO export button in the SettingsView.
    /// `nil` until a session is loaded.
    private(set) var currentOrgId: String?

    /// Initials for the avatar bubble (home-cover profile widget).
    private(set) var avatarInitials: String = "?"

    /// Sanitized institution links of the current org ("Meine Hochschule").
    private(set) var hochschulLinks: [ExternalLink] = []

    /// Mensa descriptor of the current org (optional mensa home widget);
    /// `nil` when the institution does not list the `mensa` feature.
    private(set) var mensaProvider: MensaProvider?

    /// The org's mensa source, or `nil` without the registry feature: no
    /// tile and no OpenMensa request then, even when `links.mensa` is set.
    static func mensaProvider(of snapshot: Organization, presentation: OrgSnapshotPresentation) -> MensaProvider? {
        MensaCapability.isEnabled(for: snapshot) ? presentation.mensaProvider : nil
    }

    /// Whether the mensa tile can show anything: registry feature `mensa`
    /// and a presentable `links.mensa`. Gates the home tile catalogue.
    var isMensaAvailable: Bool {
        self.mensaProvider?.isPresentable ?? false
    }

    /// Validated support address of the current org's e-learning / Stud.IP
    /// service, for the "Hilfe & Support" settings section. `nil` -> the
    /// institution row is hidden and only app support is offered.
    private(set) var supportEmail: String?
    private(set) var privacyPolicyURL: URL?

    /// Stud.IP user id from the local profile cache; `nil` until the profile
    /// has synced.
    private(set) var currentUserId: String?

    /// Whether the institution lists Blubber; gates the home widget catalogue.
    private(set) var isBlubberAvailable = false
    /// Polling intervals for the chats, validated from the org record.
    private(set) var blubberPollIntervals: BlubberPollIntervals = .defaults
    /// Host profile, chat and course pictures may be loaded from (the institution's Stud.IP).
    private(set) var blubberMediaHost = ""
    /// The institution while the app can read its forums, `nil` otherwise; gates the forum widget.
    private(set) var forumSite: Organization?
    /// Local marker for the home tile; refreshed without any request.
    private(set) var blubberHasUnread = false
    /// The institution's logo for the settings, `nil` when the discovery
    /// names none.
    private(set) var institutionLogo: InstitutionLogoSource?

    /// The operator notice to show once after connecting, or `nil`. Set on
    /// every session-state load from the site's snapshot and the locally
    /// confirmed version; cleared by ``confirmPendingDisclaimer()``.
    private(set) var pendingDisclaimer: PendingDisclaimer?

    /// Loads the session-derived state. Prefers `UserProfile/initials` from
    /// the local cache (populated after a `/users/me` sync); falls back to
    /// `Organization/shortTitle` while the profile sync has not yet run.
    func loadSessionState(_ dependencies: AppDependencies) async {
        guard
            let session = try? await dependencies.sessionStateRepository.loadCurrentSession()
        else { return }

        // Pass the org ID to SettingsView for DSGVO export.
        self.currentOrgId = session.orgId

        // Resolve institution links + mensa provider from the org snapshot for
        // the "Meine Hochschule" settings section (pure, tested in StudIpCore).
        if let snapshot = session.decodeOrgSnapshot() {
            let presentation = OrgSnapshotPresentation.resolve(from: snapshot)
            self.hochschulLinks = presentation.hochschulLinks
            self.mensaProvider = Self.mensaProvider(of: snapshot, presentation: presentation)
            self.supportEmail = presentation.supportEmail
            self.privacyPolicyURL = presentation.privacyPolicyURL
            self.isBlubberAvailable = BlubberCapability.isEnabled(for: snapshot)
            self.blubberPollIntervals = BlubberPollIntervals(for: snapshot)
            self.forumSite = ForumCapability.isOverviewAvailable(for: snapshot) ? snapshot : nil
            self.blubberMediaHost = snapshot.jsonApiBaseUrl.host ?? ""
            self.institutionLogo = InstitutionLogoSource(organization: snapshot)
            // The next background refresh is scheduled with the site's
            // interval, also from a process the system starts for it.
            dependencies.backgroundSyncSettings.siteRefreshMinutes = snapshot.backgroundSyncIntervalMinutes
            // Operator notice: show it once per site until its version
            // matches the one the person already confirmed here.
            let confirmed = await DisclaimerConfirmationStore.shared.confirmedVersion(orgId: session.orgId)
            self.pendingDisclaimer = DisclaimerGate.pending(
                for: snapshot,
                confirmedVersion: confirmed,
                languageCode: Self.deviceLanguageCode
            )
        }

        if let profile = try? await dependencies.userProfileRepository.find(
            forOrgId: session.orgId
        ) {
            self.avatarInitials = profile.initials
            self.currentUserId = profile.id
        } else if let snapshot = session.decodeOrgSnapshot() {
            self.avatarInitials = snapshot.shortTitle
        }

        // Set org_id as soon as available.
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "0.0"
        await dependencies.matomoClient.setDimensions(
            MatomoDimensions(orgId: session.orgId, appVersion: version)
        )
        // Pull the opt-in state from the settings – the user can toggle it at any
        // time in SettingsView; the value is the single source of truth in
        // `UserDefaults`.
        await dependencies.matomoClient.setEnabled(
            UserDefaults.standard.bool(forKey: "analytics.matomo.enabled")
        )
    }

    /// The device language, e.g. `"en-US"` or `"de"`; `"de"` when the
    /// system names none. ``DisclaimerGate`` reads the `en` prefix from it.
    private static var deviceLanguageCode: String {
        Locale.preferredLanguages.first ?? "de"
    }

    /// Stores the shown notice as confirmed for the current site and clears
    /// it, so the blocking cover closes and does not return until the
    /// operator changes the text.
    func confirmPendingDisclaimer() async {
        guard let pending = self.pendingDisclaimer else { return }
        await DisclaimerConfirmationStore.shared.confirm(orgId: pending.orgId, version: pending.version)
        self.pendingDisclaimer = nil
    }

    /// Cold-start feed fan-out: fires the user-feed-only pulls (events, news)
    /// plus the message aggregation as detached tasks so the UI path doesn't
    /// wait – the widgets read from the warm cache on first tab open. The full
    /// per-course aggregation runs lazily when the user opens the
    /// events / announcements tab. No-op until a session is loaded.
    ///
    /// The per-tab view-model refreshes (courses / schedule) stay in the view
    /// since they drive the view-owned tab view models.
    func runColdStartFeedSync(_ dependencies: AppDependencies) {
        guard let orgId = currentOrgId else { return }
        let deps = dependencies
        Task.detached { await deps.eventSyncService.syncUserFeedOnly(orgId: orgId) }
        Task.detached { await deps.announcementSyncService.syncUserFeedOnly(orgId: orgId) }
        Task.detached { await deps.messageSyncService.syncAggregated(orgId: orgId) }
    }

    /// Reads the Stud.IP user-id from the local profile cache. Returns `nil`
    /// when the profile hasn't synced yet; callers then wait for a later sync.
    func resolveCurrentUserId(_ dependencies: AppDependencies) async -> String? {
        guard let orgId = currentOrgId else { return nil }
        if let currentUserId { return currentUserId }
        do {
            let profile = try await dependencies.userProfileRepository.find(forOrgId: orgId)
            self.currentUserId = profile?.id
            return profile?.id
        } catch {
            return nil
        }
    }
}

// MARK: - Blubber

extension MainTabShellModel {
    /// Sends chat messages an earlier attempt left on the device. An open
    /// channel does this by itself; without one nobody else would.
    func sendWaitingChatMessages(with worker: BlubberOutboxWorker) async {
        guard self.isBlubberAvailable, let orgId = self.currentOrgId else { return }
        await worker.drain(orgId: orgId, session: self.session)
    }

    /// Re-reads the stored chats and updates the home tile marker. Local
    /// only: no request leaves the app for this.
    func refreshBlubberUnread(_ dependencies: AppDependencies) async {
        guard self.isBlubberAvailable, let orgId = self.currentOrgId else {
            self.blubberHasUnread = false
            return
        }
        let currentUserId = self.currentUserId ?? ""
        self.blubberHasUnread = await dependencies.blubberSyncService.hasUnread(
            orgId: orgId,
            currentUserId: currentUserId,
            hiddenAuthorIds: HiddenAuthorsStore.hiddenIds(forOrgId: orgId).subtracting([currentUserId])
        )
    }
}
