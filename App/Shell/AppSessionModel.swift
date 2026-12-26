//
//  AppSessionModel.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Session lifecycle behind ``RootView``: cold-start restore, login
//  completion, session expiry, logout / hard reset and the lifecycle
//  timestamps. The view only switches on ``state``.
//

import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Top-level routing state of the app.
enum AppBootstrapState: Equatable {
    case booting
    case needsLogin
    case loggedIn
    case storeUnavailable(StoreRecoveryModel)

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.booting, .booting), (.needsLogin, .needsLogin), (.loggedIn, .loggedIn): true
        case let (.storeUnavailable(left), .storeUnavailable(right)): left === right
        default: false
        }
    }
}

@Observable
@MainActor
final class AppSessionModel {
    private(set) var state: AppBootstrapState = .booting
    private(set) var loginViewModel: LoginViewModel?

    /// Bumped when a background refresh replaced the stored org snapshot, so
    /// the tab shell re-reads the snapshot-derived state without a re-login.
    private(set) var orgSnapshotRefreshToken = 0

    /// Mirrors the reduce-motion setting; state transitions skip animation.
    var reduceMotion = false

    /// Host of the instance a connect link named while the app is signed
    /// in; drives the "already connected" alert.
    var linkWhileSignedIn: String?

    /// Spotlight result or Handoff activity the tabs still have to open. It
    /// can arrive while the session is being restored, before any tab exists.
    private(set) var continuedActivity: ContinuedActivity?

    /// A connect link that arrived before the bootstrap decided the route.
    private var pendingLink: URL?

    /// Set while an expired session is torn down.
    private var isEndingExpiredSession = false

    private let dependencies: AppDependencies
    private let teardown: SessionTeardownService
    /// A Spotlight clear an interrupted sign-out still owed; the reindex of
    /// the restored account runs after it.
    private var pendingSpotlightClear: Task<Void, Never>?

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "root")

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.teardown = SessionTeardownService(dependencies: dependencies)
    }

    // MARK: - Bootstrap

    func bootstrap() async {
        let bootstrapToken = BootTimeline.shared.beginInterval(BootPhase.bootstrap)
        defer { BootTimeline.shared.endInterval(bootstrapToken) }

        // A rejected refresh token has already cleared the tokens; clear the
        // remaining session artefacts and route back to login.
        // The seeded UI-test session carries a dummy token, so the first
        // background sync is rejected by the server. Tearing the session
        // down here would drop the run back to the login and hide the very
        // surfaces it is meant to audit. Always `false` in release.
        let ignoresExpiry = UITestMode.isSeededSession
        // Both handlers return at once and tear down on their own: the
        // request that hit the refusal waits for them, and the teardown
        // waits for the syncs that request belongs to.
        await self.dependencies.authService.setSessionExpirationHandler { [weak self] orgId in
            guard ignoresExpiry == false else { return }
            let epoch = SessionEpoch.shared.current
            Task { await self?.handleSessionExpiry(orgId: orgId, epoch: epoch) }
        }
        await self.dependencies.authService.setAccessRefusedHandler { [weak self] orgId, reason, epoch in
            guard ignoresExpiry == false else { return }
            Task { await self?.handleAccessRefused(orgId: orgId, reason: reason, epoch: epoch) }
        }

        #if DEBUG
            // Signed-in accessibility audit: fills the in-memory store
            // before the session is read, so the bootstrap below takes
            // the normal restore path instead of routing to the login.
            if UITestMode.isSeededSession { await UITestSeed.apply(to: self.dependencies) }
        #endif

        if self.loginViewModel == nil {
            self.loginViewModel = self.makeLoginViewModel()
        }

        guard self.routeToStoreRecoveryIfNeeded() == false else { return }

        // A sign-out whose detached purges were cut short by quitting the
        // app finishes them now – before a session is restored, so they
        // cannot remove what the next account puts there.
        self.pendingSpotlightClear = await self.teardown.resumePendingPurges()

        do {
            let sessionRestoreToken = BootTimeline.shared.beginInterval(BootPhase.sessionRestore)
            let session = try await dependencies.sessionStateRepository.loadCurrentSession()
            BootTimeline.shared.endInterval(
                sessionRestoreToken,
                info: session == nil ? "no_session" : "session_found"
            )
            self.clearKeychainOfPreviousInstall(hasStoredSession: session != nil)
            await self.discardUnfinishedSignIns(connectedOrgId: session?.orgId)
            guard let session else {
                Self.logger.info("Bootstrap: no session → LoginRootView")
                BootTimeline.shared.event(BootPhase.loginUIPresented)
                self.showLogin()
                return
            }
            try await self.restore(session)
        } catch {
            // The session cannot be restored (unreadable Keychain, store
            // error). Routing straight to the login would leave the previous
            // account's data, tokens and Files location behind for whoever
            // signs in next – tear it down like a sign-out.
            Self.logger.error("Bootstrap check failed: \(error.localizedDescription, privacy: .public)")
            await self.teardown.logout()
            self.showLogin()
        }
    }

    /// Keychain items survive an uninstall, the store does not: on the
    /// first launch of an install without a stored session, the tokens,
    /// calendar keys and device ids of a previous install are removed.
    /// UI-test launches run on ephemeral stores and leave the Keychain alone.
    private func clearKeychainOfPreviousInstall(hasStoredSession: Bool) {
        guard UITestMode.isUITest == false else { return }
        if KeychainInstallReset.runOnce(hasStoredSession: hasStoredSession) {
            Self.logger.info("Bootstrap: first launch of this install → Keychain items of a previous install removed")
        }
    }

    /// The app was quit between storing the tokens of a sign-in and its
    /// session: nobody uses those tokens, so they are deleted and revoked.
    /// The tokens of the connected site belong to its session.
    private func discardUnfinishedSignIns(connectedOrgId: String?) async {
        for organization in UnfinishedSignIn.organizations() {
            if organization.id == connectedOrgId {
                UnfinishedSignIn.finish(orgId: organization.id)
                continue
            }
            Self.logger.info("Bootstrap: unfinished sign-in → tokens dropped")
            try? await self.dependencies.authService.logout(organization: organization)
        }
    }

    /// Routes to the connect screen, with a link that arrived meanwhile.
    private func showLogin() {
        self.continuedActivity = nil
        self.state = .needsLogin
        self.openPendingLink()
    }

    /// Opens the link that arrived before the route was known, now that it is.
    private func openPendingLink() {
        guard let link = self.pendingLink else { return }
        self.pendingLink = nil
        self.handleOpenURL(link)
    }

    /// A session with a pre-discovery site id (`campus`, `nord`, `dev`, …):
    /// its tokens and data go, and the connect screen opens with the host
    /// it pointed at, asking the person to confirm the instance once more.
    private func migrateLegacySession(_ session: SessionState) async {
        let address = SiteMigration.address(of: session)
        Self.logger.info("Bootstrap: session of a former fixed site → reconnect")
        await self.teardown.logout()
        self.loginViewModel?.prepare(address: address, notice: .reconnect)
        let linkWaiting = self.pendingLink != nil
        self.showLogin()
        if let address, linkWaiting == false {
            Task { await self.loginViewModel?.open(ConnectRequest(address: address, code: nil)) }
        }
    }

    private func restore(_ session: SessionState) async throws {
        guard SiteMigration.isLegacy(session.orgId) == false else {
            await self.migrateLegacySession(session)
            return
        }
        // A session row without tokens: a refresh proved the grant dead and
        // dropped them – the device was removed in Stud.IP, or its sign-in
        // expired – or they were deleted while the app was not running.
        // (A reinstall is the other way round – Keychain items survive it,
        // the store does not; `clearKeychainOfPreviousInstall` handles
        // that case.) Treat it as signed out, and clean up like a
        // sign-out: the rows, file cache and calendar key of that account
        // must not wait for whoever signs in next.
        let tokens = try await dependencies.authService.currentTokens(for: session.orgId)
        guard tokens != nil else {
            Self.logger.info("Bootstrap: session present but no tokens → teardown + login")
            await self.teardown.logout()
            BootTimeline.shared.event(BootPhase.loginUIPresented, info: "tokens_missing")
            self.loginViewModel?.prepare(address: Self.address(of: session.orgId), notice: .deviceRemoved)
            self.showLogin()
            return
        }

        // Tenant-scoped preference stores answer with defaults until bound.
        PinnedCoursesRepository.shared.activate(orgId: session.orgId)
        HomeLayoutRepository.shared.activate(orgId: session.orgId)
        CourseLayoutRepository.shared.activate(orgId: session.orgId)

        Self.logger
            .info("Bootstrap: cold start with session \(session.orgId, privacy: .private(mask: .hash)) → MainTabView")
        BootTimeline.shared.event(BootPhase.mainTabPresented, info: "cold_start")
        // School colours before the first paint.
        if let snapshot = session.decodeOrgSnapshot() {
            self.dependencies.colorSchemeProvider.apply(from: snapshot)
        }
        self.state = .loggedIn
        self.openPendingLink()
        // Fire-and-forget so neither the directory nor the indexer can
        // delay the first paint. Each one carries the session epoch: a
        // sign-out before it finishes must not see the Files location, the
        // session row or the Spotlight items of this account come back.
        let epoch = SessionEpoch.shared.current
        Task { await FileProviderAppGroupWriter.publish(session: session, epoch: epoch) }
        Task { await self.refreshOrgSnapshotIfChanged(current: session, epoch: epoch) }
        self.reindexSpotlight(epoch: epoch)
    }

    /// Hands what the signed-in account has stored to the iPhone search.
    private func reindexSpotlight(epoch: SessionEpoch.Token) {
        Task.detached { [deps = self.dependencies, pendingClear = self.pendingSpotlightClear] in
            await pendingClear?.value
            guard let session = try? await deps.sessionStateRepository.loadCurrentSession() else { return }
            await SpotlightReindexCoordinator(dependencies: deps).reindex(orgId: session.orgId, epoch: epoch)
        }
    }

    /// An unreadable local database cannot restore a session; shows the
    /// reset screen instead of a login that would silently fail to persist.
    private func routeToStoreRecoveryIfNeeded() -> Bool {
        guard self.dependencies.persistenceController.isStoreLoaded == false else { return false }
        Self.logger.error("Bootstrap: local store unavailable → recovery screen")
        self.state = .storeUnavailable(StoreRecoveryModel(
            persistence: self.dependencies.persistenceController,
            completeReset: { [weak self] in await self?.hardReset() }
        ))
        return true
    }

    /// Replaces the stored snapshot when the instance's discovery changed
    /// since the last start (name, branding, links, endpoints on the same
    /// host). Best effort: an unreachable or invalid discovery keeps the
    /// stored snapshot, and the discovery is only asked of the stored host.
    private func refreshOrgSnapshotIfChanged(current session: SessionState, epoch: SessionEpoch.Token) async {
        guard let address = Self.address(of: session.orgId) else { return }
        let fresh: Organization
        do {
            fresh = try await self.dependencies.discoveryClient.discover(address).organization
        } catch {
            Self.logger.debug("Org snapshot refresh skipped: \(ConnectMessage.logReason(error), privacy: .public)")
            return
        }
        guard session.decodeOrgSnapshot() != fresh else { return }
        // Signed out while the instance answered: saving would recreate
        // the session row the logout just removed.
        guard SessionEpoch.shared.isCurrent(epoch) else { return }
        do {
            let updated = try session.withUpdatedOrgSnapshot(fresh)
            try await self.dependencies.sessionStateRepository.save(updated)
            await FileProviderAppGroupWriter.publish(session: updated, epoch: epoch)
            self.dependencies.colorSchemeProvider.apply(from: fresh)
            self.orgSnapshotRefreshToken &+= 1
            Self.logger.info("Org snapshot refreshed for \(session.orgId, privacy: .private(mask: .hash))")
        } catch {
            Self.logger.debug("Org snapshot persist skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Connect links

    /// A URL of the app's scheme arrived. Connect links go to the connect
    /// screen; nothing connects without the person's confirmation there.
    /// OAuth callbacks belong to the running browser sign-in and are left
    /// alone.
    func handleOpenURL(_ url: URL) {
        guard url.scheme?.lowercased() == ConnectLink.scheme, url.path != "/oauth2/callback" else { return }
        switch self.state {
        case .booting:
            self.pendingLink = url
        case .needsLogin:
            Task { await self.loginViewModel?.openLink(url) }
        case .loggedIn:
            // One site at a time: the person signs out first.
            guard case let .success(request) = ConnectLink.parse(url) else { return }
            self.linkWhileSignedIn = request.address.id
        case .storeUnavailable:
            break
        }
    }

    // MARK: - Spotlight and Handoff

    /// Keeps the activity until the tabs open it. Its content belongs to an
    /// account, so without a session it leads nowhere.
    func continueActivity(_ activity: NSUserActivity) {
        switch self.state {
        case .booting, .loggedIn:
            guard let continued = ContinuedActivity(activity) else { return }
            self.continuedActivity = continued
        case .needsLogin, .storeUnavailable:
            break
        }
    }

    func continuedActivityHandled() {
        self.continuedActivity = nil
    }

    // MARK: - Login

    /// Binds the tenant's stores and colours, then shows the tabs, so the
    /// first paint already has the school's colours.
    func completeLogin() async {
        let epoch = SessionEpoch.shared.current
        let session = await self.activateTenantStores(epoch: epoch)
        BootTimeline.shared.event(BootPhase.mainTabPresented, info: "post_login")
        self.transition(to: .loggedIn)
        self.dependencies.backgroundSyncService.scheduleNext()
        if let session {
            // Must not delay the first paint, as on a cold start.
            Task { await FileProviderAppGroupWriter.publish(session: session, epoch: epoch) }
        }
    }

    /// Returns the bound session; `nil` when there is none.
    private func activateTenantStores(epoch: SessionEpoch.Token) async -> SessionState? {
        guard
            let session = await (try? self.dependencies.sessionStateRepository.loadCurrentSession()),
            // A sign-out that overtook the session read keeps the stores
            // of the signed-out account deactivated.
            SessionEpoch.shared.isCurrent(epoch)
        else { return nil }
        PinnedCoursesRepository.shared.activate(orgId: session.orgId)
        HomeLayoutRepository.shared.activate(orgId: session.orgId)
        CourseLayoutRepository.shared.activate(orgId: session.orgId)
        if let snapshot = session.decodeOrgSnapshot() {
            self.dependencies.colorSchemeProvider.apply(from: snapshot)
        }
        return session
    }

    // MARK: - Teardown

    /// Guarded so late expiry signals cannot re-run the teardown once the
    /// user is back on the login screen.
    ///
    /// A dead grant at the plugin's token endpoint means the device was
    /// removed in Stud.IP (or its sign-in expired): the site's local data
    /// goes, and the connect screen opens with the host filled in.
    private func handleSessionExpiry(orgId: String, epoch: SessionEpoch.Token) async {
        await self.endSession(orgId: orgId, epoch: epoch, reason: "refresh token dead", notice: .deviceRemoved)
    }

    /// The plugin refused the person's app access outright: root blocked them
    /// for the app, or the operator keeps admin and root out. As with an
    /// expired session the local data goes and the connect screen opens, but
    /// the notice names the reason and says Stud.IP in the browser stays usable.
    private func handleAccessRefused(orgId: String, reason: AccessRefusal, epoch: SessionEpoch.Token) async {
        await self.endSession(
            orgId: orgId, epoch: epoch, reason: "app access \(reason.rawValue)", notice: ConnectNotice(reason)
        )
    }

    /// Ends the session the server gave up on. Only that session: an answer
    /// that arrives after a sign-out, or names another site than the one
    /// signed in to, changes nothing.
    private func endSession(orgId: String, epoch: SessionEpoch.Token, reason: String, notice: ConnectNotice) async {
        // Every sync running at the time hears the same answer; one teardown
        // is enough.
        guard self.state == .loggedIn, self.isEndingExpiredSession == false else { return }
        self.isEndingExpiredSession = true
        defer { self.isEndingExpiredSession = false }
        let session = try? await self.dependencies.sessionStateRepository.loadCurrentSession()
        if let session, session.orgId != orgId { return }
        guard SessionEpoch.shared.isCurrent(epoch) else { return }
        Self.logger.warning("Session ended by the server (\(reason, privacy: .public)) → teardown + connect screen")
        await self.teardown.logout()
        self.returnToLogin(address: Self.address(of: orgId), notice: notice)
    }

    /// The site id (host and base path) as an address; `nil` for an id
    /// that is not one.
    private static func address(of orgId: String) -> InstanceAddress? {
        try? InstanceAddress(id: orgId, allowLoopback: ConnectLink.allowsLoopback)
    }

    func logout() async {
        await self.teardown.logout()
        self.returnToLogin()
    }

    func hardReset() async {
        await self.teardown.hardReset()
        self.returnToLogin()
    }

    /// Every sign-in starts from a fresh login view model. A reused one still
    /// carries the completion flag of the previous sign-in, so the next
    /// completion would never be observed and the login would hang.
    private func returnToLogin(address: InstanceAddress? = nil, notice: ConnectNotice? = nil) {
        let loginViewModel = self.makeLoginViewModel()
        loginViewModel.prepare(address: address, notice: notice)
        self.loginViewModel = loginViewModel
        self.continuedActivity = nil
        self.transition(to: .needsLogin)
        self.openPendingLink()
    }

    private func makeLoginViewModel() -> LoginViewModel {
        LoginViewModel(
            authService: self.dependencies.authService,
            sessionStateRepository: self.dependencies.sessionStateRepository,
            services: .live(
                discovery: self.dependencies.discoveryClient,
                authService: self.dependencies.authService,
                deviceIds: self.dependencies.deviceIdStore,
                deviceName: UIDevice.current.model
            ),
            devServer: DevServerConfig.server
        )
    }

    private func transition(to newState: AppBootstrapState) {
        withAnimation(self.reduceMotion ? nil : StudAppAnimation.standard) {
            self.state = newState
        }
    }

    // MARK: - Lifecycle timestamps

    func sceneDidBecomeActive() {
        Task { await self.persistForegroundStamp() }
        Task { await self.dependencies.matomoClient.track(.appOpen) }
    }

    func sceneDidEnterBackground() {
        // Apple's recommended moment to (re)submit the refresh request; a
        // pending one is replaced, so repeated submits are harmless.
        if self.state == .loggedIn {
            self.dependencies.backgroundSyncService.scheduleNext()
            // The iPhone search is used outside the app: bring it up to
            // date with what this visit loaded, the first one included.
            self.reindexSpotlight(epoch: SessionEpoch.shared.current)
        }
        Task { await self.persistBackgroundStamp() }
        Task { await self.dependencies.matomoClient.track(.appBackground) }
    }

    private func persistForegroundStamp() async {
        do {
            try await self.dependencies.sessionStateRepository.updateLastForegroundAt(Date())
        } catch {
            Self.logger.error("updateLastForegroundAt failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persistBackgroundStamp() async {
        do {
            try await self.dependencies.sessionStateRepository.updateLastBackgroundedAt(Date())
        } catch {
            Self.logger.error("updateLastBackgroundedAt failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
