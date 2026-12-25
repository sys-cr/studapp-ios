//
//  LoginViewModel.swift
//  App / Features / Login
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State of the connect flow: an address typed, a QR code scanned or a
//  connect link opened → the instance's discovery → the person confirms
//  name and host → the pairing code is redeemed, or the person signs in in
//  the system browser and the device registers itself → "Signed in as …".
//
//  Nothing connects without the confirmation, and a flow the person left
//  (cancelled, replaced, failed) leaves no tokens behind.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// View model of ``LoginRootView``.
@Observable
@MainActor
final class LoginViewModel {
    /// Where the flow stands.
    enum Step: Equatable {
        case address
        case discovering(InstanceAddress)
        case confirm(ConnectCandidate)
        case connecting(ConnectCandidate, Activity)
        case connected(ConnectCandidate, userName: String?)
        /// Signed in, but the device could not be registered; the tokens are
        /// kept until the person retries or gives up.
        case registrationFailed(ConnectCandidate)
    }

    /// What a connecting flow is waiting for.
    enum Activity: Equatable {
        case pairing, browser, registering
    }

    // MARK: - State

    private(set) var step: Step = .address
    /// The address field.
    var addressText = ""
    /// Error or hint for the current step; `nil` when there is none.
    var message: ConnectMessage?
    /// The site whose discovery failed last, for the connection request.
    private(set) var failedAddress: InstanceAddress?
    /// Why the connect screen is shown again, above the address field.
    private(set) var notice: ConnectNotice?
    /// Organisation of a running browser sign-in, for the overlay.
    var authorizing: Organization?
    /// `true` once the person continued from "Signed in as …".
    private(set) var didCompleteLogin = false

    /// What a retry of the device registration needs after it failed.
    private struct PendingRegistration {
        let device: DeviceIdentity
        let tokens: OAuth2Tokens
    }

    private var pendingRegistration: PendingRegistration?

    /// The developer's test instance (debug builds only).
    let devServer: DevServerConfig.DevServer?

    // MARK: - Dependencies

    private let authService: any AuthService
    private let sessionStateRepository: (any SessionStateRepository)?
    private let services: ConnectServices

    private var work: Task<Void, Never>?
    /// Bumped per flow, so a late result of a left flow can tell that nobody
    /// waits for it any more.
    private var attempt = 0

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "connect")

    init(
        authService: any AuthService,
        sessionStateRepository: (any SessionStateRepository)? = nil,
        services: ConnectServices,
        devServer: DevServerConfig.DevServer? = nil
    ) {
        self.authService = authService
        self.sessionStateRepository = sessionStateRepository
        self.services = services
        self.devServer = devServer
    }

    /// The prepared mail asking for the connection, while the message
    /// offers it; `nil` otherwise.
    var connectionRequestURL: URL? {
        guard self.message?.offersConnectionRequest == true else { return nil }
        return ConnectionRequest.mailtoURL(for: self.failedAddress)
    }

    // MARK: - Entry

    /// Shows the screen again with `address` filled in and why.
    func prepare(address: InstanceAddress?, notice: ConnectNotice?) {
        self.addressText = address?.id ?? ""
        self.notice = notice
    }

    /// The address field was submitted.
    func submitAddress() async {
        switch AddressInput.parse(self.addressText) {
        case let .success(request):
            await self.open(request)
        case let .failure(reason):
            Self.logger.info("Address rejected: \(reason.rawValue, privacy: .public)")
            self.message = .invalidAddress
        }
    }

    /// A connect link reached the app.
    func openLink(_ url: URL) async {
        switch ConnectLink.parse(url) {
        case let .success(request):
            await self.open(request)
        case let .failure(reason):
            // The reason only – the link may carry a code.
            Self.logger.info("Connect link rejected: \(reason.rawValue, privacy: .public)")
            self.back()
            self.message = .invalidLink
        }
    }

    /// A QR code was read. `false` when it is not a Stud.IP code, so the
    /// scanner keeps looking.
    func handleScan(_ text: String) -> Bool {
        guard case let .success(request) = ConnectLink.parse(text) else { return false }
        Task { await self.open(request) }
        return true
    }

    /// Connects the developer's test instance (debug builds).
    func openDevServer() async {
        guard let devServer else { return }
        await self.open(ConnectRequest(address: devServer.address, code: nil))
    }

    /// Fetches the discovery of `request` and asks for confirmation.
    func open(_ request: ConnectRequest) async {
        let abandoned = self.takePendingRegistration()
        let attempt = self.begin()
        self.addressText = request.address.id
        self.message = nil
        // A refusal belongs to the attempt that met it; this one may be for
        // another site, or the access may be back.
        if self.notice?.isAccessRefusal == true { self.notice = nil }
        self.step = .discovering(request.address)
        await self.run {
            // Before the discovery: a new sign-in to the same site can only
            // follow it, so this never removes the newer tokens.
            if let abandoned { await self.discard(abandoned, stale: false) }
            await self.discover(request, attempt: attempt)
        }
    }

    /// Back to the address field.
    func back() {
        self.stop()
        self.message = nil
        self.dropPendingRegistration()
        self.step = .address
    }

    /// Registers the device once more after it failed; the sign-in stays.
    func retryRegistration() async {
        guard case let .registrationFailed(candidate) = self.step,
              let pending = self.pendingRegistration else { return }
        let attempt = self.begin()
        self.message = nil
        await self.run {
            do {
                guard try await self.registerOrHold(
                    candidate, device: pending.device, tokens: pending.tokens, attempt: attempt
                ) else { return }
                self.pendingRegistration = nil
                try await self.finishConnecting(candidate, tokens: pending.tokens, attempt: attempt)
            } catch {
                self.pendingRegistration = nil
                await self.discard(candidate.organization, stale: self.isCurrent(attempt) == false)
                guard self.isCurrent(attempt) else { return }
                self.fail(candidate, error)
            }
        }
    }

    /// Gives up after a failed registration: the sign-in is dropped, nothing
    /// stays connected.
    func abandonRegistration() {
        guard case let .registrationFailed(candidate) = self.step else { return }
        self.stop()
        self.dropPendingRegistration()
        self.step = .confirm(candidate.withoutCode())
    }

    private func dropPendingRegistration() {
        guard let organization = self.takePendingRegistration() else { return }
        Task { await self.discard(organization, stale: false) }
    }

    /// Ends the wait for a retry and returns the organisation whose tokens
    /// are to be dropped; `nil` when no registration is pending.
    private func takePendingRegistration() -> Organization? {
        guard case let .registrationFailed(candidate) = self.step, self.pendingRegistration != nil else { return nil }
        self.pendingRegistration = nil
        return candidate.organization
    }

    // MARK: - Connect

    /// Redeems the code of the confirmed candidate, or signs in in the
    /// browser when there is none.
    func connect() async {
        guard case let .confirm(candidate) = self.step else { return }
        guard candidate.canRedeem, let code = candidate.code else {
            await self.signInWithBrowser()
            return
        }
        await self.perform(candidate, .pairing) { auth, organization, device in
            try await auth.redeemPairingCode(code, for: organization, device: device)
        }
    }

    /// Signs in in the system browser (PKCE) with the instance's client.
    func signInWithBrowser() async {
        guard case let .confirm(candidate) = self.step else { return }
        // A site with app-connect connects the device at the code exchange
        // and may ask for the app's attestation there; the core way of the
        // debug fallback takes neither.
        let named = candidate.hasAppConnect
        await self.perform(candidate, .browser) { auth, organization, device in
            if named {
                return try await PairingResult(tokens: auth.authorize(organization: organization, device: device))
            }
            return try await PairingResult(tokens: auth.authorize(organization: organization))
        }
    }

    /// Cancels a running sign-in; whatever it still returns is dropped.
    func cancelAuthorization() {
        let candidate = self.currentCandidate
        self.stop()
        if let candidate { self.step = .confirm(candidate) }
    }

    /// The person continued from "Signed in as …".
    func finish() {
        guard case .connected = self.step else { return }
        self.didCompleteLogin = true
    }

    // MARK: - Flow

    private func discover(_ request: ConnectRequest, attempt: Int) async {
        do {
            let discovery = try await self.services.discover(request.address)
            guard self.isCurrent(attempt) else { return }
            self.step = .confirm(ConnectCandidate(address: request.address, discovery: discovery, code: request.code))
        } catch {
            guard self.isCurrent(attempt) else { return }
            if case DiscoveryError.notAvailable = error,
               let fallback = self.devFallback(for: request.address) {
                self.step = .confirm(fallback)
                return
            }
            Self.logger.info("Discovery failed: \(ConnectMessage.logReason(error), privacy: .public)")
            self.step = .address
            self.failedAddress = request.address
            self.message = ConnectMessage(error)
        }
    }

    /// Debug builds: the test instance without app-connect, signed in with
    /// the configured client and the core endpoints.
    private func devFallback(for address: InstanceAddress) -> ConnectCandidate? {
        guard let devServer, devServer.address == address,
              let organization = devServer.fallbackOrganization() else { return nil }
        return ConnectCandidate(address: address, organization: organization)
    }

    private typealias ObtainTokens = @MainActor (any AuthService, Organization, DeviceIdentity) async throws
        -> PairingResult

    private func perform(_ candidate: ConnectCandidate, _ activity: Activity, obtain: @escaping ObtainTokens) async {
        let attempt = self.begin()
        self.message = nil
        self.step = .connecting(candidate, activity)
        if activity == .browser { self.authorizing = candidate.organization }
        await self.run { await self.complete(candidate, activity, attempt: attempt, obtain: obtain) }
    }

    private func complete(
        _ candidate: ConnectCandidate,
        _ activity: Activity,
        attempt: Int,
        obtain: ObtainTokens
    ) async {
        let organization = candidate.organization
        var obtained = false
        do {
            let device = try self.services.deviceIdentity(organization.id)
            let result = try await obtain(self.authService, organization, device)
            let tokens = result.tokens
            obtained = true
            try self.ensureCurrent(attempt)
            if activity == .browser { self.authorizing = nil }
            if activity == .browser, candidate.hasAppConnect {
                guard try await self.registerOrHold(candidate, device: device, tokens: tokens, attempt: attempt)
                else { return }
            }
            try await self.finishConnecting(
                candidate, tokens: tokens, confirmedNotice: result.confirmedNoticeVersion, attempt: attempt
            )
        } catch {
            if activity == .browser, self.isCurrent(attempt) { self.authorizing = nil }
            if obtained {
                await self.discard(organization, stale: self.isCurrent(attempt) == false)
            }
            guard self.isCurrent(attempt) else { return }
            self.fail(candidate, error)
        }
    }

    /// Registers the device after a browser sign-in. A refused registration
    /// holds the flow at `.registrationFailed` with the tokens kept, so a
    /// retry needs no new sign-in; returns `false` then. A person kept out of
    /// the app gets no retry: that refusal is thrown.
    private func registerOrHold(
        _ candidate: ConnectCandidate,
        device: DeviceIdentity,
        tokens: OAuth2Tokens,
        attempt: Int
    ) async throws -> Bool {
        self.step = .connecting(candidate, .registering)
        do {
            try await self.services.registerDevice(device, candidate.organization)
        } catch let DeviceRegistrationError.accessRefused(refusal) {
            throw DeviceRegistrationError.accessRefused(refusal)
        } catch let error as DeviceRegistrationError {
            try self.ensureCurrent(attempt)
            Self.logger.info("Device registration failed: \(ConnectMessage.logReason(error), privacy: .public)")
            self.pendingRegistration = PendingRegistration(device: device, tokens: tokens)
            self.step = .registrationFailed(candidate)
            return false
        }
        try self.ensureCurrent(attempt)
        return true
    }

    /// Saves the session and shows whose account is connected. A notice the
    /// person confirmed in Stud.IP with the pairing code counts as confirmed
    /// here, before the main view decides whether to show it.
    private func finishConnecting(
        _ candidate: ConnectCandidate,
        tokens: OAuth2Tokens,
        confirmedNotice: String? = nil,
        attempt: Int
    ) async throws {
        let organization = candidate.organization
        let userName = try await self.signedInName(organization)
        try self.ensureCurrent(attempt)
        try await self.saveSession(organization, tokens: tokens)
        if self.isCurrent(attempt), let confirmedNotice {
            await self.services.confirmNotice(organization.id, confirmedNotice)
        }
        guard self.isCurrent(attempt) else {
            await self.discard(organization, stale: true, session: true)
            return
        }
        self.step = .connected(candidate, userName: userName?.isEmpty == false ? userName : nil)
    }

    /// Whose account is connected, `nil` when the instance does not say: the
    /// name is a courtesy, and only a refused person ends the flow here.
    private func signedInName(_ organization: Organization) async throws -> String? {
        do {
            return try await self.services.signedInName(organization)
        } catch {
            guard ConnectNotice(refusalIn: error) != nil else { return nil }
            throw error
        }
    }

    /// Back to the confirmation with the reason. A refused code is dropped,
    /// so the next attempt is the browser sign-in. A person kept out of the
    /// app gets the address screen with the notice instead: neither another
    /// code nor the browser would change the answer.
    private func fail(_ candidate: ConnectCandidate, _ error: Error) {
        if let notice = ConnectNotice(refusalIn: error) {
            Self.logger.info("Connect refused: \(ConnectMessage.logReason(error), privacy: .public)")
            self.message = nil
            self.notice = notice
            self.step = .address
            return
        }
        let message = ConnectMessage(error)
        if message != nil {
            Self.logger.info("Connect failed: \(ConnectMessage.logReason(error), privacy: .public)")
        }
        let keepsCode = (error as? PairingError).map { $0 == .unreachable } ?? true
        self.step = .confirm(keepsCode ? candidate : candidate.withoutCode())
        self.message = message
    }

    private func saveSession(_ organization: Organization, tokens: OAuth2Tokens) async throws {
        guard let sessionStateRepository else { return }
        let session = try SessionState.fresh(from: organization, subClaim: tokens.sub)
        try await sessionStateRepository.save(session)
        UnfinishedSignIn.finish(orgId: organization.id)
        BootTimeline.shared.event(BootPhase.sessionSaved)
    }

    /// Removes the tokens (and the session, if one was saved) of a flow
    /// that did not finish. For a left (`stale`) flow only while no newer
    /// flow for the same organisation runs or has finished – its tokens
    /// are the new ones. A newer flow for another one changes nothing.
    private func discard(_ organization: Organization, stale: Bool, session: Bool = false) async {
        if stale {
            guard self.currentCandidate?.organization.id != organization.id
                || self.isWaitingForConfirmation else { return }
        }
        if session { await self.clearSession(of: organization) }
        try? await self.authService.logout(organization: organization)
    }

    private func clearSession(of organization: Organization) async {
        guard let sessionStateRepository,
              let stored = try? await sessionStateRepository.loadCurrentSession(),
              stored.orgId == organization.id else { return }
        try? await sessionStateRepository.clearCurrentSession()
    }

    // MARK: - Task bookkeeping

    private func begin() -> Int {
        self.work?.cancel()
        self.attempt += 1
        return self.attempt
    }

    private func stop() {
        self.work?.cancel()
        self.work = nil
        self.attempt += 1
        self.authorizing = nil
    }

    private func run(_ body: @escaping @MainActor () async -> Void) async {
        let task = Task { await body() }
        self.work = task
        await task.value
    }

    private func isCurrent(_ attempt: Int) -> Bool {
        Task.isCancelled == false && attempt == self.attempt
    }

    private func ensureCurrent(_ attempt: Int) throws {
        guard self.isCurrent(attempt) else { throw CancellationError() }
    }

    private var currentCandidate: ConnectCandidate? {
        switch self.step {
        case let .confirm(candidate), let .connecting(candidate, _), let .connected(candidate, _),
             let .registrationFailed(candidate): candidate
        case .address, .discovering: nil
        }
    }

    private var isWaitingForConfirmation: Bool {
        if case .confirm = self.step { return true }
        return false
    }
}
