//
//  SyncTestSupport.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared fixtures for the sync-service tests: a barrier that holds a run at
//  a known point, and a mock server that answers every collection empty.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

/// Barrier a sync run passes through. It stops there until the test opens
/// it – or until the passing task is cancelled, which it records, so a test
/// can wait for a cancellation to arrive instead of sleeping.
actor SyncGate {
    private var isOpen = false
    private var arrivals = 0
    private(set) var observedCancellation = false
    private var passers: [CheckedContinuation<Void, Never>] = []
    private var reachWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    private var cancellationWaiters: [CheckedContinuation<Void, Never>] = []

    /// Called by the code under test.
    func pass() async {
        self.arrivals += 1
        let ready = self.reachWaiters.filter { $0.count <= self.arrivals }
        self.reachWaiters.removeAll { $0.count <= self.arrivals }
        ready.forEach { $0.continuation.resume() }
        guard self.isOpen == false else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { self.passers.append($0) }
        } onCancel: {
            Task { await self.cancelPass() }
        }
    }

    /// Returns once `count` runs arrived at the gate.
    func reached(count: Int = 1) async {
        if self.arrivals >= count { return }
        await withCheckedContinuation { self.reachWaiters.append((count, $0)) }
    }

    /// Returns once a waiting run was cancelled.
    func cancelled() async {
        if self.observedCancellation { return }
        await withCheckedContinuation { self.cancellationWaiters.append($0) }
    }

    /// Lets every waiting and future run through.
    func open() {
        self.isOpen = true
        self.passers.forEach { $0.resume() }
        self.passers.removeAll()
    }

    private func cancelPass() {
        guard self.passers.isEmpty == false else { return }
        self.observedCancellation = true
        self.passers.forEach { $0.resume() }
        self.passers.removeAll()
        self.cancellationWaiters.forEach { $0.resume() }
        self.cancellationWaiters.removeAll()
    }
}

/// Mock Stud.IP that knows one signed-in user and answers every other
/// collection route empty. The user id is switchable to model a second
/// account signing in.
enum EmptyServer {
    static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    private static let lock = NSLock()
    private nonisolated(unsafe) static var userIdStorage = "u-1"

    /// Id `users/me` answers with.
    static var userId: String {
        get { self.lock.withLock { self.userIdStorage } }
        set { self.lock.withLock { self.userIdStorage = newValue } }
    }

    /// Installs the router; `status` other than 200 fails every route but
    /// `users/me`.
    static func install(status: Int = 200) {
        MockURLProtocol.handler = { req in try self.route(req, status: status) }
    }

    /// The router `install` uses; the fault matrix passes it through for
    /// requests a fault does not hit.
    static func route(_ req: URLRequest) throws -> (HTTPURLResponse, Data) {
        try self.route(req, status: 200)
    }

    private static func route(_ req: URLRequest, status: Int) throws -> (HTTPURLResponse, Data) {
        let path = req.url?.path ?? ""
        if path.hasSuffix("/users/me") {
            let body = #"{"data":{"type":"users","id":"\#(Self.userId)","attributes":{"username":"x"}}}"#
            return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 200), Data(body.utf8))
        }
        if status != 200 {
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: status),
                Data(#"{"errors":[{"status":"\#(status)"}]}"#.utf8)
            )
        }
        return (
            MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
            Data(#"{"data":[],"links":{"next":null}}"#.utf8)
        )
    }

    /// A fresh client per call, so no user id is cached across "accounts".
    /// Every request stops at `gate` before it goes out.
    static func makeClient(passing gate: SyncGate? = nil) -> JsonApiClient {
        JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { await gate?.pass(); return "test-token" },
            session: MockURLProtocol.makeSession()
        )
    }
}

// MARK: - Fault matrix

/// Token store behind a fault run's client. A 401 triggers the client's
/// refresh hook, which rotates the token here – the invariant is that the
/// run ends with a token still present (a failed request is no reason to
/// sign the user out) and without a refresh storm.
final class FaultTokenVault: @unchecked Sendable {
    private let state = LockedValue<(token: String?, refreshes: Int)>(("token-0", 0))

    var token: String? {
        self.state.value.token
    }

    var refreshes: Int {
        self.state.value.refreshes
    }

    func current() throws -> String {
        guard let token = self.token else { throw URLError(.userAuthenticationRequired) }
        return token
    }

    func refresh() {
        self.state.mutate { $0 = ("token-\($0.refreshes + 1)", $0.refreshes + 1) }
    }

    /// A client for `EmptyServer.baseURL` wired to this vault.
    func makeClient() -> JsonApiClient {
        JsonApiClient(
            baseURL: EmptyServer.baseURL,
            tokenProvider: { try self.current() },
            onUnauthorized: { self.refresh() },
            session: MockURLProtocol.makeSession()
        )
    }
}

/// Which requests of a run the fault hits.
enum FaultScope: String, CaseIterable {
    /// Every request, the user lookup included – the run fails at its first
    /// step.
    case everyRequest
    /// Everything but `users/me`, which the mock server answers – the run
    /// gets past the lookup and fails on the data routes.
    case allButUserLookup

    func applies(to request: URLRequest) -> Bool {
        switch self {
        case .everyRequest: true
        case .allButUserLookup: request.url?.path.hasSuffix("/users/me") == false
        }
    }
}

/// One service run under a fault: the operation and the probes the
/// invariant reads before and after it.
struct FaultCase {
    /// The operation; a thrown error is an acceptable outcome of a fault.
    var operation: @Sendable () async throws -> Void
    /// Fingerprint of every local row the operation may touch. Must be the
    /// same after the run: a fault is never a reason to delete, rewrite or
    /// add a row.
    var store: @Sendable () async -> String
    /// The outbox, when the operation delivers queued items.
    var outbox: (@Sendable () async -> [BlubberOutboxItem])?
    /// The token store behind the client.
    var vault: FaultTokenVault
    /// Organisation whose sync capabilities must stay untouched.
    var orgId: String
}

enum FaultMatrix {
    /// A run that takes longer than this under a fault counts as hung – the
    /// real waits are recorded, not slept, so every run is quick.
    static let hangLimit: Duration = .seconds(20)

    /// Runs the case `make` builds under every fault and scope and checks the
    /// invariant: no hang, local store unchanged, no outbox item left in
    /// `.sending`, the token still there, no refresh storm, no requested
    /// rate-limit wait beyond the cap, and no fault mistaken for a server
    /// that rejects `updated_since`. A trap would take the process down,
    /// which fails the run as well. `make` is called once per combination,
    /// so every run starts from fresh fixtures.
    static func assertSurvivesEveryFault(
        faults: [TransportFault] = TransportFault.allCases,
        scopes: [FaultScope] = FaultScope.allCases,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ make: @Sendable () async throws -> FaultCase
    ) async throws {
        for scope in scopes {
            for fault in faults {
                try await self.run(fault, scope: scope, file: file, line: line, make)
            }
        }
    }

    private static func run(
        _ fault: TransportFault,
        scope: FaultScope,
        file: StaticString,
        line: UInt,
        _ make: @Sendable () async throws -> FaultCase
    ) async throws {
        let label = "[\(scope.rawValue) / \(fault.rawValue)]"
        MockURLProtocol.reset()
        EmptyServer.userId = "u-1"
        TransportFault.install(fault, where: { scope.applies(to: $0) }, passthrough: EmptyServer.route)
        let faultCase = try await make()
        await SyncCapabilityStore.shared.clear(orgId: faultCase.orgId)
        let storeBefore = await faultCase.store()
        let outboxBefore = await faultCase.outbox?() ?? []

        let waits = LockedValue<[Duration]>([])
        let record: @Sendable (Duration) async throws -> Void = { duration in
            waits.mutate { $0.append(duration) }
        }
        let finished = await RateLimitRetry.$standardSleep.withValue(record) {
            await self.completes(within: self.hangLimit) { try? await faultCase.operation() }
        }

        XCTAssertTrue(finished, "\(label) operation hung", file: file, line: line)
        let storeAfter = await faultCase.store()
        XCTAssertEqual(storeAfter, storeBefore, "\(label) local store changed", file: file, line: line)
        if let outbox = faultCase.outbox {
            let items = await outbox()
            XCTAssertFalse(
                items.contains { $0.state == .sending },
                "\(label) outbox item left in .sending",
                file: file,
                line: line
            )
            XCTAssertEqual(
                Set(items.map(\.id)),
                Set(outboxBefore.map(\.id)),
                "\(label) outbox lost or gained items",
                file: file,
                line: line
            )
        }
        XCTAssertNotNil(faultCase.vault.token, "\(label) token lost", file: file, line: line)
        XCTAssertLessThanOrEqual(
            faultCase.vault.refreshes,
            MockURLProtocol.recordedRequests.count,
            "\(label) more token refreshes than requests",
            file: file,
            line: line
        )
        for wait in waits.value {
            XCTAssertLessThanOrEqual(
                wait,
                RateLimitRetry.maxRetryAfter,
                "\(label) uncapped wait",
                file: file,
                line: line
            )
        }
        for resource in SyncResource.allCases {
            let rejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(
                orgId: faultCase.orgId, resource: resource
            )
            XCTAssertFalse(rejected, "\(label) fault taken for an updated_since rejection", file: file, line: line)
        }
        await SyncCapabilityStore.shared.clear(orgId: faultCase.orgId)
        MockURLProtocol.reset()
    }

    /// `true` when `body` returned before `limit` ran out.
    private static func completes(
        within limit: Duration,
        _ body: @Sendable @escaping () async -> Void
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await body()
                return true
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}
