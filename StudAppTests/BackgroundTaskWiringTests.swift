//
//  BackgroundTaskWiringTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  `BGTaskScheduler` wants a launch handler for every identifier the app
//  declares in `BGTaskSchedulerPermittedIdentifiers`, registered before the
//  app finishes launching. Background sync was dead for a while because the
//  service existed but nobody called `register()`; these tests hold the
//  declaration, the service and the launch wiring together.
//

import BackgroundTasks
@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class BackgroundTaskWiringTests: XCTestCase {
    /// The identifiers the app's `Info.plist` permits.
    private func permittedIdentifiers() throws -> Set<String> {
        let declared = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        let identifiers = try XCTUnwrap(declared, "Info.plist declares no BGTaskSchedulerPermittedIdentifiers")
        XCTAssertFalse(identifiers.isEmpty)
        return Set(identifiers)
    }

    /// The test host is the app itself, so its launch already ran: every
    /// permitted identifier has to be registered with the system scheduler.
    func test_launch_registersEveryPermittedIdentifier() throws {
        let permitted = try self.permittedIdentifiers()
        let registered = BGTaskSchedulerAdapter.registeredIdentifiers

        XCTAssertTrue(
            permitted.isSubset(of: registered),
            "not registered at launch: \(permitted.subtracting(registered).sorted())"
        )
    }

    func test_backgroundSyncService_registersEveryPermittedIdentifier() throws {
        let permitted = try self.permittedIdentifiers()
        let scheduler = RecordingScheduler()
        let deps = AppDependencies.makeDefault()
        let service = BackgroundSyncService(
            fileRefSyncService: deps.fileRefSyncService,
            sessionStateRepository: deps.sessionStateRepository,
            semesterRepository: deps.semesterRepository,
            activityPoller: ActivityNotificationPoller(
                fetch: { _, _, _ in nil },
                dispatcher: deps.notificationDispatcher,
                settings: deps.backgroundSyncSettings
            ),
            settings: deps.backgroundSyncSettings,
            scheduler: scheduler
        )

        service.register()

        XCTAssertEqual(scheduler.identifiers, permitted)
    }
}

/// Records the identifiers a service registers.
private final class RecordingScheduler: BGTaskSchedulerProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var registered: Set<String> = []

    var identifiers: Set<String> {
        self.lock.withLock { self.registered }
    }

    func register(
        forTaskWithIdentifier identifier: String,
        using _: DispatchQueue?,
        launchHandler _: @Sendable @escaping (any BGTaskProtocol) -> Void
    ) -> Bool {
        self.lock.withLock { _ = self.registered.insert(identifier) }
        return true
    }

    func submit(_: BGTaskRequest) throws {}

    func cancel(taskRequestWithIdentifier _: String) {}
}
