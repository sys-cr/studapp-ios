//
//  SessionTeardownService.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Logout and "delete all local data" (GDPR Art. 17). Every step is best
//  effort: a failure is logged and the teardown continues, so the app never
//  ends up half signed out. The order of the steps is deliberate.
//

import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI

@MainActor
struct SessionTeardownService {
    /// The individual teardown steps, injected so the order is testable.
    struct Operations {
        /// Ends the session generation. Runs first: every sync, widget,
        /// Spotlight or Files publish still in the air sees its epoch go
        /// stale and drops its result instead of writing it back after the
        /// wipe below.
        var endSession: () -> Void
        var currentOrgId: () async -> String?
        var revokeTokens: (_ orgId: String) async throws -> Void
        var clearSyncCapabilities: (_ orgId: String) async -> Void
        /// Drops the cached JSON:API client so the next account resolves its
        /// own user id instead of inheriting the previous one.
        var invalidateApiClient: (_ orgId: String) async -> Void
        var wipeTenantStore: (_ orgId: String) async throws -> Void
        var deleteCalendarKey: (_ orgId: String) throws -> Void
        var deleteDeviceId: (_ orgId: String) throws -> Void
        /// Forgets the id of the site's App Attest key.
        var deleteAppAttestKey: (_ orgId: String) throws -> Void = { _ in }
        var purgeFileCache: (_ orgId: String) async throws -> Void
        /// Cancels the sync services' in-flight runs, waits for them and
        /// clears their session caches (cooldown results carrying the
        /// previous user id, the file sync's per-session skip set).
        var resetSyncServices: () async -> Void
        var clearTenantPreferences: () -> Void
        var clearSession: () async throws -> Void
        var clearSpotlightIndex: () async -> Void
        var resetTheme: () -> Void
        var clearWidgetCache: () -> Void
        /// Withdraws pending reminders before sessions.
        var clearReminders: () async -> Void
        /// Removes the Files-app location and the session published to it.
        var clearFileProvider: () async -> Void
        /// Removes what the app left outside its stores: exports and scans in
        /// `tmp`, delivered notifications, saved user activities and the
        /// per-tenant UserDefaults entries.
        var clearDeviceTraces: () async -> Void = {}
        /// Forgets which operator notices the person confirmed. Only for the
        /// erasure of all local data; a sign-out keeps them.
        var clearConfirmedNotices: () async -> Void = {}
        /// Where the detached steps note what they still owe, so a quit app
        /// finishes them on the next launch. `nil` keeps no record.
        var pendingPurge: PendingPurge?
    }

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "root")

    private let operations: Operations

    init(operations: Operations) {
        self.operations = operations
    }

    // MARK: - Logout

    /// Tokens, tenant data, per-tenant preferences, session, Spotlight,
    /// theme, widget cache and the Files location. Idempotent;
    /// runs cleanly without tokens or session.
    func logout() async {
        await self.endSession(erasing: false)
    }

    /// The teardown behind ``logout()`` and ``hardReset()``. The organisation
    /// is read once, at the start: the wipe removes the session that names it.
    private func endSession(erasing: Bool) async {
        let timeline = BootTimeline.shared.beginInterval(BootPhase.logout)
        let ops = self.operations
        await Self.step("sessionEpoch") { ops.endSession() }
        let orgId = await ops.currentOrgId()
        if let orgId {
            await self.revokeAccess(orgId: orgId)
        }
        // After the credentials are gone, so no new run can start, and
        // before the wipe, so no cancelled run can still write into it.
        await Self.step("syncServices") { await ops.resetSyncServices() }
        if erasing {
            if let orgId { await self.purgeTenantCache(orgId: orgId) }
            await ops.clearConfirmedNotices()
        }
        if let orgId {
            await self.clearTenant(orgId: orgId)
        }
        // Pinned courses and home layout live in UserDefaults, which outlive
        // Core Data and the Keychain.
        await Self.step("preferences") { ops.clearTenantPreferences() }
        await Self.step("session") {
            do {
                try await ops.clearSession()
            } catch {
                Self.logger.error("Logout: SessionState clear failed – \(error.localizedDescription, privacy: .public)")
            }
        }
        await Self.step("theme") { ops.resetTheme() }
        await Self.step("widgetCache") { ops.clearWidgetCache() }
        await Self.step("reminders") { await ops.clearReminders() }
        await Self.step("fileProvider") { await ops.clearFileProvider() }
        await Self.step("deviceTraces") { await ops.clearDeviceTraces() }
        // The previous tenant's items must not surface in system search.
        // Slow (one round trip per category) and not needed for the next
        // sign-in, so the login screen does not wait for it – noted first,
        // so a quit app finishes it on the next launch.
        ops.pendingPurge?.noteSpotlight()
        Task(priority: .utility) {
            await Self.step("spotlight") { await ops.clearSpotlightIndex() }
            ops.pendingPurge?.settleSpotlight()
        }
        BootTimeline.shared.endInterval(timeline)
        Self.logger.info("Logout finished → LoginRootView")
    }

    /// Runs one teardown step and records how long it took.
    private static func step(_ name: String, _ body: () async -> Void) async {
        let token = BootTimeline.shared.beginInterval(BootPhase.logoutStep, info: name)
        await body()
        BootTimeline.shared.endInterval(token)
    }

    private func revokeAccess(orgId: String) async {
        let ops = self.operations
        await Self.step("revokeTokens") {
            do {
                try await ops.revokeTokens(orgId)
            } catch {
                Self.logger.error(
                    "Logout: AuthService error (token storage clear) – \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        // A re-login against a possibly upgraded server starts clean.
        await Self.step("syncCapabilities") { await ops.clearSyncCapabilities(orgId) }
        await Self.step("apiClient") { await ops.invalidateApiClient(orgId) }
    }

    private func clearTenant(orgId: String) async {
        let ops = self.operations
        await Self.step("coreDataWipe") {
            do {
                try await ops.wipeTenantStore(orgId)
            } catch {
                Self.logger
                    .error("Logout: Core Data tenant wipe failed – \(error.localizedDescription, privacy: .public)")
            }
        }
        // Non-expiring calendar credential.
        await Self.step("calendarKey") { try? ops.deleteCalendarKey(orgId) }
        // Connecting again is a new device; no id outlives the account.
        await Self.step("deviceId") { try? ops.deleteDeviceId(orgId) }
        // The site's attested key belongs to this connection as well.
        await Self.step("appAttestKey") { try? ops.deleteAppAttestKey(orgId) }
        // Downloaded attachments live on disk, outside Core Data. Slow on a
        // full cache and irrelevant to the next sign-in, so it runs detached
        // – noted first, so a quit app finishes it on the next launch.
        ops.pendingPurge?.noteFileCache(orgId)
        Task(priority: .utility) {
            await Self.step("fileCache") {
                do {
                    try await ops.purgeFileCache(orgId)
                    ops.pendingPurge?.settleFileCache(orgId)
                } catch {
                    Self.logger
                        .error("Logout: file-cache purge failed – \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    // MARK: - Unfinished purges

    /// Finishes what an earlier sign-out noted but did not complete – the app
    /// was quit while the detached steps ran. Runs at launch, before a
    /// session is restored; a purge that fails again stays noted.
    ///
    /// The file cache is purged before this returns. The Spotlight clear can
    /// take a minute, so it runs on and is handed back: whoever indexes the
    /// restored account waits for it, or it would delete the fresh items.
    @discardableResult
    func resumePendingPurges() async -> Task<Void, Never>? {
        let ops = self.operations
        guard let pending = ops.pendingPurge else { return nil }
        for orgId in pending.fileCacheOrgIds {
            do {
                try await ops.purgeFileCache(orgId)
                pending.settleFileCache(orgId)
            } catch {
                Self.logger.error("Pending file-cache purge failed – \(error.localizedDescription, privacy: .public)")
            }
        }
        guard pending.spotlight else { return nil }
        return Task(priority: .utility) {
            await ops.clearSpotlightIndex()
            pending.settleSpotlight()
        }
    }

    // MARK: - Hard reset

    /// Local-data erasure: the regular logout, which also waits for the purge
    /// of the tenant cache and forgets the confirmed notices. The
    /// security-event audit log is retained.
    func hardReset() async {
        await self.endSession(erasing: true)
    }

    private func purgeTenantCache(orgId: String) async {
        let ops = self.operations
        do { try await ops.wipeTenantStore(orgId) } catch {
            Self.logger.error("HardReset: Core Data tenant wipe – \(error.localizedDescription, privacy: .public)")
        }
        do { try await ops.purgeFileCache(orgId) } catch {
            Self.logger.error("HardReset: file-cache – \(error.localizedDescription, privacy: .public)")
        }
        try? ops.deleteCalendarKey(orgId)
        ops.clearWidgetCache()
        Self.logger.info("HardReset finished – tenant cache cleared.")
    }
}

extension SessionTeardownService {
    /// What an account leaves on the device besides its rows, tokens and
    /// files. For a sign-in over an account whose sign-out was cut short:
    /// the session epoch and the new account's tokens stay untouched.
    static func clearTracesOfReplacedAccount(spotlight: SpotlightIndexer) async {
        CourseColorChoices().clearAll()
        WidgetAppGroupWriter.clear()
        SessionReminders.clearAtSignOut()
        await DeviceTraces.clear()
        Task(priority: .utility) { await spotlight.deleteAll() }
    }

    /// Production wiring.
    init(dependencies deps: AppDependencies) {
        self.init(operations: Operations(
            endSession: {
                SessionEpoch.shared.advance()
                ServerProblemReporter.shared.reset()
            },
            // The Files-app context is the fallback: after a store recovery
            // the session row is gone, but tokens, calendar key and file
            // cache of the org still have to go.
            currentOrgId: {
                if let orgId = await (try? deps.sessionStateRepository.loadCurrentSession())?.orgId {
                    return orgId
                }
                return FileProviderContextStore.shared()?.load()?.orgId
            },
            revokeTokens: { try await deps.authService.logout(for: $0) },
            clearSyncCapabilities: { await SyncCapabilityStore.shared.clear(orgId: $0) },
            invalidateApiClient: { await deps.jsonApiClientFactory.invalidate(orgId: $0) },
            wipeTenantStore: { try await deps.persistenceController.deleteAllData(forOrgId: $0) },
            deleteCalendarKey: { try deps.icalKeyStore.delete(forOrgId: $0) },
            deleteDeviceId: { try deps.deviceIdStore.deleteDeviceId(for: $0) },
            deleteAppAttestKey: { try deps.appAttestKeyStore.deleteKeyId(for: $0) },
            purgeFileCache: { try await deps.fileDownloadService.purgeCache(forOrgId: $0) },
            // Bounded: a request that ignores cancellation (a token refresh
            // inside the auth stack) must not keep the user on a spinning
            // logout. A run that outlives the bound still finds its epoch
            // stale and writes nothing.
            resetSyncServices: {
                _ = await BackgroundTaskDeadline.run(timeout: 10) {
                    async let files: Void = deps.fileRefSyncService.reset()
                    async let messages: Void = deps.messageSyncService.reset()
                    async let events: Void = deps.eventSyncService.reset()
                    async let announcements: Void = deps.announcementSyncService.reset()
                    async let blubber: Void = deps.blubberSyncService.reset()
                    // A drain of the chat outbox is a sync in the other
                    // direction: stopped here, it cannot post a queued message
                    // of the previous account or write its row after the wipe.
                    async let outbox: Void = deps.blubberOutboxWorker.reset()
                    async let forum: Void = deps.forumSyncService.reset()
                    // Courseware pages live in memory only; the epoch above
                    // already makes them unreachable, this frees them.
                    async let courseware: Void = deps.coursewareStore.clear()
                    _ = await (files, messages, events, announcements, blubber, outbox, forum, courseware)
                    return true
                }
            },
            clearTenantPreferences: {
                PinnedCoursesRepository.shared.clear()
                HomeLayoutRepository.shared.clear()
                CourseLayoutRepository.shared.clear()
                CourseColorChoices().clearAll()
                PinnedCoursesRepository.shared.deactivate()
                HomeLayoutRepository.shared.deactivate()
                CourseLayoutRepository.shared.deactivate()
            },
            clearSession: { try await deps.sessionStateRepository.clearCurrentSession() },
            clearSpotlightIndex: { await deps.spotlightIndexer.deleteAll() },
            resetTheme: { deps.colorSchemeProvider.reset() },
            clearWidgetCache: { WidgetAppGroupWriter.clear() },
            clearReminders: { SessionReminders.clearAtSignOut() },
            clearFileProvider: { await FileProviderAppGroupWriter.clear() },
            clearDeviceTraces: { await DeviceTraces.clear() },
            clearConfirmedNotices: { await DisclaimerConfirmationStore.shared.clearAll() },
            pendingPurge: PendingPurge()
        ))
    }
}
