//
//  SessionTeardownServiceTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import XCTest

@MainActor
final class SessionTeardownServiceTests: XCTestCase {
    private struct StepError: Error {}

    /// Records every teardown step in call order.
    private final class Recorder {
        var steps: [String] = []
        var failing: Set<String> = []

        func record(_ step: String) throws {
            self.steps.append(step)
            if self.failing.contains(step) { throw StepError() }
        }
    }

    private func makeService(
        orgId: String?,
        recorder: Recorder,
        pendingPurge: PendingPurge? = nil
    ) -> SessionTeardownService {
        SessionTeardownService(operations: .init(
            endSession: { try? recorder.record("endSession") },
            currentOrgId: { recorder.steps.append("currentOrgId"); return orgId },
            revokeTokens: { try recorder.record("revokeTokens:\($0)") },
            clearSyncCapabilities: { try? recorder.record("clearSyncCapabilities:\($0)") },
            invalidateApiClient: { try? recorder.record("invalidateApiClient:\($0)") },
            wipeTenantStore: { try recorder.record("wipeTenantStore:\($0)") },
            deleteCalendarKey: { try recorder.record("deleteCalendarKey:\($0)") },
            deleteDeviceId: { try recorder.record("deleteDeviceId:\($0)") },
            purgeFileCache: { try recorder.record("purgeFileCache:\($0)") },
            resetSyncServices: { try? recorder.record("resetSyncServices") },
            clearTenantPreferences: { try? recorder.record("clearTenantPreferences") },
            clearSession: { try recorder.record("clearSession") },
            clearSpotlightIndex: { try? recorder.record("clearSpotlightIndex") },
            resetTheme: { try? recorder.record("resetTheme") },
            clearWidgetCache: { try? recorder.record("clearWidgetCache") },
            clearReminders: { try? recorder.record("clearReminders") },
            clearFileProvider: { try? recorder.record("clearFileProvider") },
            clearConfirmedNotices: { try? recorder.record("clearConfirmedNotices") },
            pendingPurge: pendingPurge
        ))
    }

    /// The steps the login screen waits for, in order. The file-cache purge
    /// and the Spotlight clear run detached – see `backgroundSteps`.
    private static let logoutSteps = [
        "endSession",
        "currentOrgId",
        "revokeTokens:org",
        "clearSyncCapabilities:org",
        "invalidateApiClient:org",
        "resetSyncServices",
        "wipeTenantStore:org",
        "deleteCalendarKey:org",
        "deleteDeviceId:org",
        "clearTenantPreferences",
        "clearSession",
        "resetTheme",
        "clearWidgetCache",
        "clearReminders",
        "clearFileProvider"
    ]

    /// Slow and irrelevant to the next sign-in, so they must not block it.
    private static let backgroundSteps = ["purgeFileCache:org", "clearSpotlightIndex"]

    func test_logoutRunsAllStepsInOrder() async {
        let recorder = Recorder()
        await self.makeService(orgId: "org", recorder: recorder).logout()
        XCTAssertEqual(recorder.steps, Self.logoutSteps)
        await self.eventually(recorder, contains: Self.backgroundSteps)
    }

    func test_logoutWithoutSessionSkipsTenantSteps() async {
        let recorder = Recorder()
        await self.makeService(orgId: nil, recorder: recorder).logout()
        XCTAssertEqual(recorder.steps, [
            "endSession",
            "currentOrgId",
            "resetSyncServices",
            "clearTenantPreferences",
            "clearSession",
            "resetTheme",
            "clearWidgetCache",
            "clearReminders",
            "clearFileProvider"
        ])
        await self.eventually(recorder, contains: ["clearSpotlightIndex"])
    }

    func test_logoutContinuesWhenStepsFail() async {
        let recorder = Recorder()
        recorder.failing = ["revokeTokens:org", "wipeTenantStore:org", "purgeFileCache:org", "clearSession"]
        await self.makeService(orgId: "org", recorder: recorder).logout()
        XCTAssertEqual(recorder.steps, Self.logoutSteps)
    }

    /// The revoke reads its endpoint from the session, which goes with the
    /// wipe: it runs before, and every later step keeps the organisation.
    func test_hardReset_revokesBeforeTheWipe_andRunsEveryLogoutStep() async throws {
        let recorder = Recorder()
        await self.makeService(orgId: "org", recorder: recorder).hardReset()

        let wipe = try XCTUnwrap(Self.logoutSteps.firstIndex(of: "wipeTenantStore:org"))
        XCTAssertEqual(recorder.steps, Self.logoutSteps[..<wipe] + [
            "wipeTenantStore:org",
            "purgeFileCache:org",
            "deleteCalendarKey:org",
            "clearWidgetCache",
            // Only here: a sign-out keeps what the person confirmed.
            "clearConfirmedNotices"
        ] + Self.logoutSteps[wipe...])
    }

    // MARK: - Unfinished purges

    private func makePendingPurge() throws -> PendingPurge {
        let suite = "SessionTeardownServiceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        self.addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return PendingPurge(defaults: defaults)
    }

    /// The detached steps are noted before they start – an app quit while
    /// they run leaves the note – and the note goes once they are done.
    func test_logout_notesDetachedPurges_andSettlesThemWhenDone() async throws {
        let recorder = Recorder()
        let pending = try self.makePendingPurge()

        await self.makeService(orgId: "org", recorder: recorder, pendingPurge: pending).logout()

        await self.eventually(recorder, contains: Self.backgroundSteps)
        let deadline = ContinuousClock.now + .seconds(2)
        while pending.spotlight || pending.fileCacheOrgIds.isEmpty == false, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(pending.fileCacheOrgIds, [])
        XCTAssertFalse(pending.spotlight)
    }

    /// A purge that fails stays noted for the next launch.
    func test_logout_failedFileCachePurge_staysNoted() async throws {
        let recorder = Recorder()
        recorder.failing = ["purgeFileCache:org"]
        let pending = try self.makePendingPurge()

        await self.makeService(orgId: "org", recorder: recorder, pendingPurge: pending).logout()
        await self.eventually(recorder, contains: Self.backgroundSteps)

        XCTAssertEqual(pending.fileCacheOrgIds, ["org"])
    }

    /// The next launch finishes what the quit app left: the file cache of
    /// the noted org and the Spotlight index.
    func test_resumePendingPurges_finishesNotedPurges() async throws {
        let recorder = Recorder()
        let pending = try self.makePendingPurge()
        pending.noteFileCache("org-a")
        pending.noteSpotlight()

        let spotlight = await self.makeService(orgId: nil, recorder: recorder, pendingPurge: pending)
            .resumePendingPurges()
        XCTAssertEqual(pending.fileCacheOrgIds, [], "the file cache is purged before the launch goes on")
        await spotlight?.value

        XCTAssertEqual(recorder.steps, ["purgeFileCache:org-a", "clearSpotlightIndex"])
        XCTAssertEqual(pending.fileCacheOrgIds, [])
        XCTAssertFalse(pending.spotlight)
    }

    /// Waits briefly for the detached steps to land.
    private func eventually(
        _ recorder: Recorder,
        contains steps: [String],
        timeout: Duration = .seconds(2)
    ) async {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if steps.allSatisfy(recorder.steps.contains) { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(steps.allSatisfy(recorder.steps.contains), "missing \(steps) in \(recorder.steps)")
    }
}
