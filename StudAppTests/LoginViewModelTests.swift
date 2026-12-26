//
//  LoginViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The connect flow: a link or address only leads to the confirmation, a
//  pairing code is redeemed only after it, a browser sign-in registers the
//  device before the app opens, and a flow the person left – cancelled,
//  tapped twice, failed – neither signs in later nor leaves tokens behind.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class LoginViewModelTests: XCTestCase {
    // MARK: - Links and discovery

    func test_link_leadsToTheConfirmation_withoutConnecting() async throws {
        let auth = GatedAuthService()
        let viewModel = Self.makeViewModel(auth: auth)

        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: true))))

        guard case let .confirm(candidate) = viewModel.step else { return XCTFail("\(viewModel.step)") }
        XCTAssertEqual(candidate.address.authority, "studip.example.org")
        XCTAssertTrue(candidate.canRedeem)
        XCTAssertEqual(viewModel.addressText, "studip.example.org")
        let calls = await auth.calls
        XCTAssertTrue(calls.isEmpty, "a link must never connect on its own")
    }

    func test_linkBelowAPath_keepsThePath() async throws {
        let viewModel = Self.makeViewModel(auth: GatedAuthService())

        try await viewModel
            .openLink(XCTUnwrap(URL(string: "de.studapp2.open:/connect?host=example.org&path=%2Fstudip")))

        guard case let .confirm(candidate) = viewModel.step else { return XCTFail("\(viewModel.step)") }
        XCTAssertEqual(candidate.address.basePath, "/studip")
        XCTAssertEqual(viewModel.addressText, "example.org/studip")
    }

    func test_invalidLink_showsAnError() async throws {
        let viewModel = Self.makeViewModel(auth: GatedAuthService())
        try await viewModel.openLink(XCTUnwrap(URL(string: "de.studapp2.open:/connect?host=192.168.1.42")))
        XCTAssertEqual(viewModel.step, .address)
        XCTAssertEqual(viewModel.message, .invalidLink)
    }

    func test_invalidAddress_showsAnError() async {
        let viewModel = Self.makeViewModel(auth: GatedAuthService())
        viewModel.addressText = "studip.example.org/stud ip"
        await viewModel.submitAddress()
        XCTAssertEqual(viewModel.step, .address)
        XCTAssertEqual(viewModel.message, .invalidAddress)
    }

    func test_typedAddressBelowAPath_leadsToTheConfirmation() async {
        let viewModel = Self.makeViewModel(auth: GatedAuthService())
        viewModel.addressText = "https://studip.example.org/studip/"
        await viewModel.submitAddress()
        guard case let .confirm(candidate) = viewModel.step else { return XCTFail("\(viewModel.step)") }
        XCTAssertEqual(candidate.organization.id, "studip.example.org/studip")
        XCTAssertEqual(viewModel.addressText, "studip.example.org/studip")
    }

    func test_discoveryErrors_returnToTheAddress() async {
        for (error, message) in [
            (DiscoveryError.notAvailable, ConnectMessage.notAvailable),
            (.updateRequired, .updateRequired),
            (.invalid(.foreignOrigin), .invalidDiscovery),
            (.unreachable, .unreachable)
        ] {
            let viewModel = Self.makeViewModel(auth: GatedAuthService(), services: Self.services(discovery: error))
            viewModel.addressText = "studip.example.org"
            await viewModel.submitAddress()
            XCTAssertEqual(viewModel.step, .address, "\(error)")
            XCTAssertEqual(viewModel.message, message, "\(error)")
        }
    }

    func test_siteWithoutAppConnect_offersTheConnectionRequest() async throws {
        let viewModel = Self.makeViewModel(auth: GatedAuthService(), services: Self.services(discovery: .notAvailable))
        viewModel.addressText = "studip.example.org"
        await viewModel.submitAddress()

        let url = try XCTUnwrap(viewModel.connectionRequestURL)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "support@studapp2.de")
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["subject"], "Anbindung gewünscht: studip.example.org")
        XCTAssertTrue(items["body"]?.contains("Adresse: studip.example.org") == true)
    }

    func test_unreachableSite_offersNoConnectionRequest() async {
        let viewModel = Self.makeViewModel(auth: GatedAuthService(), services: Self.services(discovery: .unreachable))
        viewModel.addressText = "studip.example.org"
        await viewModel.submitAddress()
        XCTAssertNil(viewModel.connectionRequestURL)
    }

    func test_scan_acceptsOnlyStudIpCodes() {
        let viewModel = Self.makeViewModel(auth: GatedAuthService())
        XCTAssertFalse(viewModel.handleScan("https://www.example.org/menu"))
        XCTAssertFalse(viewModel.handleScan("WIFI:S:guest;;"))
        XCTAssertTrue(viewModel.handleScan(
            "https://studip.example.org/plugins.php/appconnect/get#p=7K2M9QX4T8WZ3RBN6FJ5HCDV0A"
        ))
    }

    // MARK: - Pairing

    func test_pairing_signsIn_withoutBrowser_andShowsTheAccount() async throws {
        let auth = GatedAuthService(gated: false)
        let sessions = RecordingSessionRepository()
        let registrations = Recorder()
        let viewModel = Self.makeViewModel(
            auth: auth, sessions: sessions, services: Self.services(registrations: registrations)
        )
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: true))))

        await viewModel.connect()

        guard case let .connected(_, userName) = viewModel.step else { return XCTFail("\(viewModel.step)") }
        XCTAssertEqual(userName, "Test Autor")
        let calls = await auth.calls
        XCTAssertEqual(calls, ["pair:7K2M9QX4T8WZ3RBN6FJ5HCDV0A"])
        let saved = await sessions.saved
        XCTAssertEqual(saved.map(\.orgId), ["studip.example.org"])
        let registered = await registrations.count
        XCTAssertEqual(registered, 0, "the pairing grant registers the device itself")
        XCTAssertFalse(viewModel.didCompleteLogin)
        viewModel.finish()
        XCTAssertTrue(viewModel.didCompleteLogin)
    }

    func test_rejectedCode_offersTheBrowser_andSavesNothing() async throws {
        let auth = GatedAuthService(gated: false, pairingError: .codeRejected)
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(auth: auth, sessions: sessions)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: true))))

        await viewModel.connect()

        guard case let .confirm(candidate) = viewModel.step else { return XCTFail("\(viewModel.step)") }
        XCTAssertNil(candidate.code, "the next attempt is the browser sign-in")
        XCTAssertEqual(viewModel.message, .codeRejected)
        let saved = await sessions.saved
        XCTAssertTrue(saved.isEmpty)
    }

    // MARK: - Operator's notice

    /// Creating the code confirmed the notice in Stud.IP; the app must know
    /// before the person can leave the connect screen.
    func test_pairing_takesOverTheConfirmedNotice() async throws {
        let notices = NoticeRecorder()
        let auth = GatedAuthService(gated: false, confirmedNotice: "v1")
        let viewModel = Self.makeViewModel(auth: auth, services: Self.services(notices: notices))
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: true))))

        await viewModel.connect()

        guard case .connected = viewModel.step else { return XCTFail("\(viewModel.step)") }
        let confirmed = await notices.confirmed
        XCTAssertEqual(confirmed, ["studip.example.org:v1"])
    }

    func test_withoutAConfirmation_theNoticeStaysOpen() async throws {
        for code in [true, false] {
            let notices = NoticeRecorder()
            // The browser sign-in names no notice, whatever pairing would.
            let auth = GatedAuthService(gated: false, confirmedNotice: code ? nil : "v1")
            let viewModel = Self.makeViewModel(auth: auth, services: Self.services(notices: notices))
            try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: code))))
            await viewModel.connect()
            guard case .connected = viewModel.step else { return XCTFail("\(viewModel.step)") }
            let confirmed = await notices.confirmed
            XCTAssertEqual(confirmed, [])
        }
    }

    func test_failedOrCancelledPairing_confirmsNothing() async throws {
        let notices = NoticeRecorder()
        let auth = GatedAuthService(gated: false, confirmedNotice: "v1")
        let failing = Self.makeViewModel(
            auth: auth, sessions: RecordingSessionRepository(failSave: true), services: Self.services(notices: notices)
        )
        try await failing.openLink(XCTUnwrap(URL(string: Self.link(code: true))))
        await failing.connect()
        XCTAssertEqual(failing.message, .signInFailed)

        var services = Self.services(notices: notices)
        let holder = ViewModelHolder()
        services.signedInName = { _ in
            await holder.cancel()
            return "Test Autor"
        }
        let cancelled = Self.makeViewModel(auth: auth, services: services)
        holder.viewModel = cancelled
        try await cancelled.openLink(XCTUnwrap(URL(string: Self.link(code: true))))
        await cancelled.connect()
        guard case .confirm = cancelled.step else { return XCTFail("\(cancelled.step)") }

        let confirmed = await notices.confirmed
        XCTAssertEqual(confirmed, [])
    }

    // MARK: - Refused app access

    /// Neither another code nor the browser changes the answer, so the
    /// person gets the reason instead of a retry.
    func test_refusedAccess_whilePairing_showsTheNotice() async throws {
        let auth = GatedAuthService(gated: false, pairingError: .accessRefused(.blocked))
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(auth: auth, sessions: sessions)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: true))))

        await viewModel.connect()

        await self.assertRefused(viewModel, .connectBlocked, sessions: sessions)
    }

    func test_refusedAccess_inTheCodeExchange_showsTheNotice() async throws {
        let auth = GatedAuthService(gated: false, authorizeError: .accessRefused(.privileged))
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(auth: auth, sessions: sessions)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))

        await viewModel.connect()

        await self.assertRefused(viewModel, .connectPrivileged, sessions: sessions)
        XCTAssertNil(viewModel.authorizing)
    }

    func test_refusedAccess_whileRegistering_showsTheNotice_andDropsTheTokens() async throws {
        let auth = GatedAuthService(gated: false)
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(
            auth: auth, sessions: sessions, services: Self.services(registrationError: .accessRefused(.blocked))
        )
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))

        await viewModel.connect()

        await self.assertRefused(viewModel, .connectBlocked, sessions: sessions)
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertEqual(loggedOut, ["studip.example.org"])
    }

    func test_refusalNotice_goesWithTheNextAttempt() async throws {
        let viewModel = Self.makeViewModel(auth: GatedAuthService())
        for refusal in [ConnectNotice.accessBlocked, .accessPrivileged, .connectBlocked, .connectPrivileged] {
            viewModel.prepare(address: nil, notice: refusal)
            try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))
            XCTAssertNil(viewModel.notice)
        }

        viewModel.prepare(address: nil, notice: .reconnect)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))
        XCTAssertEqual(viewModel.notice, .reconnect)
    }

    /// Nothing was on the device yet, so only the notice after a session
    /// speaks of deleted data.
    func test_refusalWhileConnecting_mentionsNoDeletedData() {
        func text(_ notice: ConnectNotice) -> String {
            String(localized: String.LocalizationValue(notice.rawValue))
        }
        for (connecting, ended) in [
            (ConnectNotice.connectBlocked, ConnectNotice.accessBlocked), (.connectPrivileged, .accessPrivileged)
        ] {
            XCTAssertNotEqual(text(connecting), connecting.rawValue, "no text")
            for word in ["gelöscht", "deleted"] {
                XCTAssertFalse(text(connecting).contains(word))
            }
            XCTAssertTrue(["gelöscht", "deleted"].contains { text(ended).contains($0) })
        }
    }

    private func assertRefused(
        _ viewModel: LoginViewModel,
        _ notice: ConnectNotice,
        sessions: RecordingSessionRepository,
        line: UInt = #line
    ) async {
        XCTAssertEqual(viewModel.step, .address, line: line)
        XCTAssertEqual(viewModel.notice, notice, line: line)
        XCTAssertNil(viewModel.message, line: line)
        XCTAssertEqual(viewModel.addressText, "studip.example.org", line: line)
        let saved = await sessions.saved
        XCTAssertTrue(saved.isEmpty, line: line)
    }

    func test_codeForAnInstanceWithoutPairing_signsInInTheBrowser() async throws {
        let auth = GatedAuthService(gated: false)
        let viewModel = Self.makeViewModel(auth: auth, services: Self.services(pairing: false))
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: true))))
        guard case let .confirm(candidate) = viewModel.step else { return XCTFail("\(viewModel.step)") }
        XCTAssertTrue(candidate.pairingUnavailable)

        await viewModel.connect()

        let calls = await auth.calls
        XCTAssertEqual(calls, ["browser"])
    }

    // MARK: - Browser sign-in

    func test_browser_registersTheDevice_beforeTheAppOpens() async throws {
        let auth = GatedAuthService(gated: false)
        let registrations = Recorder()
        let viewModel = Self.makeViewModel(auth: auth, services: Self.services(registrations: registrations))
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))

        await viewModel.connect()

        guard case .connected = viewModel.step else { return XCTFail("\(viewModel.step)") }
        let registered = await registrations.count
        XCTAssertEqual(registered, 1)
    }

    func test_failedRegistration_keepsTheSignIn_andSavesNothingYet() async throws {
        let auth = GatedAuthService(gated: false)
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(
            auth: auth, sessions: sessions, services: Self.services(registrationError: .unreachable)
        )
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))

        await viewModel.connect()

        guard case .registrationFailed = viewModel.step else { return XCTFail("\(viewModel.step)") }
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertTrue(loggedOut.isEmpty, "a retry needs no new sign-in")
        let saved = await sessions.saved
        XCTAssertTrue(saved.isEmpty)
    }

    func test_retryAfterAFailedRegistration_connects_withoutANewSignIn() async throws {
        let auth = GatedAuthService(gated: false)
        let sessions = RecordingSessionRepository()
        let registrations = Recorder()
        let services = Self.services(
            registrations: registrations,
            registrationError: .unreachable,
            failingRegistrations: 1
        )
        let viewModel = Self.makeViewModel(auth: auth, sessions: sessions, services: services)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))
        await viewModel.connect()

        await viewModel.retryRegistration()

        guard case .connected = viewModel.step else { return XCTFail("\(viewModel.step)") }
        let registered = await registrations.count
        XCTAssertEqual(registered, 2)
        let saved = await sessions.saved
        XCTAssertEqual(saved.count, 1)
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertTrue(loggedOut.isEmpty)
    }

    func test_abandonAfterAFailedRegistration_signsOut_andSavesNothing() async throws {
        let auth = GatedAuthService(gated: false)
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(
            auth: auth, sessions: sessions, services: Self.services(registrationError: .unreachable)
        )
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))
        await viewModel.connect()

        viewModel.abandonRegistration()
        try await Task.sleep(for: .milliseconds(50))

        guard case .confirm = viewModel.step else { return XCTFail("\(viewModel.step)") }
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertEqual(loggedOut, ["studip.example.org"])
        let saved = await sessions.saved
        XCTAssertTrue(saved.isEmpty)
    }

    /// Another link, the same link again or an unreadable one: each leaves the
    /// held sign-in, so its tokens go.
    func test_openingALinkAfterAFailedRegistration_signsOut() async throws {
        for link in [
            "de.studapp2.open:/connect?host=other.example.org",
            Self.link(code: false),
            "de.studapp2.open:/connect?host=192.168.1.42"
        ] {
            let auth = GatedAuthService(gated: false)
            let viewModel = Self.makeViewModel(auth: auth, services: Self.services(registrationError: .unreachable))
            try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))
            await viewModel.connect()
            guard case .registrationFailed = viewModel.step else { return XCTFail("\(viewModel.step)") }

            try await viewModel.openLink(XCTUnwrap(URL(string: link)))
            try await Task.sleep(for: .milliseconds(50))

            let loggedOut = await auth.loggedOutOrgs
            XCTAssertEqual(loggedOut, ["studip.example.org"], link)
        }
    }

    func test_cancel_dropsTheLateResult_andItsTokens() async throws {
        let auth = GatedAuthService()
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(auth: auth, sessions: sessions)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))

        let flow = Task { await viewModel.connect() }
        await auth.waitForCall()
        viewModel.cancelAuthorization()
        await auth.finish()
        await flow.value

        XCTAssertFalse(viewModel.didCompleteLogin)
        XCTAssertNil(viewModel.authorizing)
        guard case .confirm = viewModel.step else { return XCTFail("\(viewModel.step)") }
        let saved = await sessions.saved
        XCTAssertTrue(saved.isEmpty)
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertEqual(loggedOut, ["studip.example.org"])
    }

    func test_doubleTap_startsOneFlow() async throws {
        let auth = GatedAuthService()
        let viewModel = Self.makeViewModel(auth: auth)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))

        let first = Task { await viewModel.connect() }
        await auth.waitForCall()
        await viewModel.connect()
        await viewModel.signInWithBrowser()
        await auth.finish()
        await first.value

        let calls = await auth.calls
        XCTAssertEqual(calls, ["browser"])
        guard case .connected = viewModel.step else { return XCTFail("\(viewModel.step)") }
    }

    func test_failedSessionSave_removesTheTokens() async throws {
        let auth = GatedAuthService(gated: false)
        let viewModel = Self.makeViewModel(auth: auth, sessions: RecordingSessionRepository(failSave: true))
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: true))))

        await viewModel.connect()

        XCTAssertFalse(viewModel.didCompleteLogin)
        XCTAssertEqual(viewModel.message, .signInFailed)
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertEqual(loggedOut, ["studip.example.org"])
    }

    // MARK: - Local test instance

    func test_devInstanceWithoutPlugin_usesTheFallbackClient_withoutRegistration() async throws {
        let auth = GatedAuthService(gated: false)
        let registrations = Recorder()
        let address = try InstanceAddress(authority: "localhost:8062", allowLoopback: true)
        let viewModel = Self.makeViewModel(
            auth: auth,
            services: Self.services(discovery: .notAvailable, registrations: registrations),
            devServer: DevServerConfig.DevServer(address: address, fallbackClientId: "dev-client")
        )

        await viewModel.openDevServer()
        guard case let .confirm(candidate) = viewModel.step else { return XCTFail("\(viewModel.step)") }
        XCTAssertFalse(candidate.hasAppConnect)
        XCTAssertEqual(candidate.organization.oauth2ClientId, "dev-client")

        await viewModel.connect()
        guard case .connected = viewModel.step else { return XCTFail("\(viewModel.step)") }
        let registered = await registrations.count
        XCTAssertEqual(registered, 0)
    }

    /// The late result of a cancelled sign-in is dropped even when the
    /// person is connected to another site by then, whose session stays.
    func test_lateResult_afterConnectingAnotherSite_losesItsTokens() async throws {
        let auth = GatedAuthService()
        let sessions = RecordingSessionRepository()
        let viewModel = Self.makeViewModel(auth: auth, sessions: sessions)
        try await viewModel.openLink(XCTUnwrap(URL(string: Self.link(code: false))))
        let cancelled = Task { await viewModel.connect() }
        await auth.waitForCall()
        viewModel.cancelAuthorization()

        let other = Self.link(code: true).replacingOccurrences(of: "studip.", with: "other.")
        try await viewModel.openLink(XCTUnwrap(URL(string: other)))
        await viewModel.connect()
        viewModel.finish()
        XCTAssertTrue(viewModel.didCompleteLogin)
        await auth.finish()
        await cancelled.value

        let loggedOut = await auth.loggedOutOrgs
        XCTAssertEqual(loggedOut, ["studip.example.org"])
        let saved = await sessions.saved
        XCTAssertEqual(saved.map(\.orgId), ["other.example.org"])
    }

    // MARK: - Fixtures

    private static func link(code: Bool) -> String {
        "de.studapp2.open:/connect?host=studip.example.org" + (code ? "&p=7K2M9QX4T8WZ3RBN6FJ5HCDV0A" : "")
    }

    private static func makeViewModel(
        auth: GatedAuthService,
        sessions: RecordingSessionRepository = RecordingSessionRepository(),
        services: ConnectServices = LoginViewModelTests.services(),
        devServer: DevServerConfig.DevServer? = nil
    ) -> LoginViewModel {
        LoginViewModel(authService: auth, sessionStateRepository: sessions, services: services, devServer: devServer)
    }

    private nonisolated static func services(
        discovery error: DiscoveryError? = nil,
        pairing: Bool = true,
        registrations: Recorder = Recorder(),
        registrationError: DeviceRegistrationError? = nil,
        failingRegistrations: Int = .max,
        notices: NoticeRecorder = NoticeRecorder()
    ) -> ConnectServices {
        ConnectServices(
            discover: { address in
                if let error { throw error }
                return InstanceDiscovery(organization: Self.organization(address), supportsPairing: pairing)
            },
            deviceIdentity: { _ in DeviceIdentity(deviceId: "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c", name: "iPhone") },
            registerDevice: { _, _ in
                await registrations.record()
                if let registrationError, await registrations.count <= failingRegistrations { throw registrationError }
            },
            signedInName: { _ in "Test Autor" },
            confirmNotice: { await notices.record("\($0):\($1)") }
        )
    }

    private nonisolated static func organization(_ address: InstanceAddress) -> Organization {
        let base = address.baseURL.absoluteString
        return Organization(
            id: address.id,
            title: "Universität Musterstadt",
            shortTitle: "",
            jsonApiBaseUrl: URL(string: base + "/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: base + "/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: base + "/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: ["courses"]
        )
    }
}

private actor Recorder {
    private(set) var count = 0

    func record() {
        self.count += 1
    }
}

private actor NoticeRecorder {
    private(set) var confirmed: [String] = []

    func record(_ notice: String) {
        self.confirmed.append(notice)
    }
}

/// Lets a service of a view model cancel that view model's flow.
@MainActor
private final class ViewModelHolder {
    var viewModel: LoginViewModel?

    func cancel() {
        self.viewModel?.cancelAuthorization()
    }
}

/// `authorize` waits until the test lets it finish, like the browser does
/// until the user signs in; pairing answers at once.
private actor GatedAuthService: AuthService {
    private(set) var calls: [String] = []
    private(set) var loggedOutOrgs: [String] = []
    private let gated: Bool
    private let pairingError: PairingError?
    private let authorizeError: AuthError?
    private let confirmedNotice: String?
    private var gate: CheckedContinuation<Void, Never>?
    private var callWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        gated: Bool = true,
        pairingError: PairingError? = nil,
        authorizeError: AuthError? = nil,
        confirmedNotice: String? = nil
    ) {
        self.confirmedNotice = confirmedNotice
        self.authorizeError = authorizeError
        self.gated = gated
        self.pairingError = pairingError
    }

    private static let tokens = OAuth2Tokens(
        accessToken: "a", refreshToken: "r", expiresAt: Date().addingTimeInterval(3_600), scope: []
    )

    func authorize(organization _: Organization) async throws -> OAuth2Tokens {
        self.calls.append("browser")
        if let authorizeError { throw authorizeError }
        if self.gated {
            await withCheckedContinuation { continuation in
                self.gate = continuation
                self.callWaiters.forEach { $0.resume() }
                self.callWaiters = []
            }
        }
        return Self.tokens
    }

    func redeemPairingCode(
        _ code: PairingCode,
        for _: Organization,
        device _: DeviceIdentity
    ) async throws -> PairingResult {
        self.calls.append("pair:\(code.value)")
        if let pairingError { throw pairingError }
        return PairingResult(tokens: Self.tokens, confirmedNoticeVersion: self.confirmedNotice)
    }

    func waitForCall() async {
        guard self.gate == nil else { return }
        await withCheckedContinuation { self.callWaiters.append($0) }
    }

    func finish() {
        self.gate?.resume()
        self.gate = nil
    }

    func refresh(for _: String) async throws -> OAuth2Tokens {
        throw AuthError.notAuthenticated
    }

    func currentTokens(for _: String) async throws -> OAuth2Tokens? {
        nil
    }

    func setSessionExpirationHandler(_: SessionExpirationHandler?) {}

    func logout(for orgId: String) async throws {
        self.loggedOutOrgs.append(orgId)
    }
}

private actor RecordingSessionRepository: SessionStateRepository {
    struct SaveFailed: Error {}

    private let failSave: Bool
    private(set) var saved: [SessionState] = []

    init(failSave: Bool = false) {
        self.failSave = failSave
    }

    func loadCurrentSession() async throws -> SessionState? {
        self.saved.last
    }

    func save(_ state: SessionState) async throws {
        if self.failSave { throw SaveFailed() }
        self.saved.append(state)
    }

    func updateLastForegroundAt(_: Date) async throws {}
    func updateLastBackgroundedAt(_: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_: Date) async throws {}

    func clearCurrentSession() async throws {
        self.saved = []
    }
}
