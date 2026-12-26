//
//  AnnouncementExpiryFilterTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Stud.IP hands out news whose publication end has passed – on a real
//  account some of them years ago. The list shows what is still valid.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class AnnouncementExpiryFilterTests: XCTestCase {
    private static let orgId = "nord"

    private static func announcement(id: String, expire: Date?) -> Announcement {
        Announcement(
            id: id,
            orgId: self.orgId,
            seminarId: nil,
            topic: id,
            bodyHtml: "",
            bodyPlain: "",
            mkdate: Date(timeIntervalSince1970: 1_600_000_000),
            chdate: Date(timeIntervalSince1970: 1_600_000_000),
            expire: expire
        )
    }

    func test_list_dropsAnnouncementsPastTheirPublicationEnd() async {
        let repository = StubAnnouncementRepository(announcements: [
            Self.announcement(id: "expired-2020", expire: Date(timeIntervalSince1970: 1_606_000_000)),
            Self.announcement(id: "valid", expire: Date(timeIntervalSinceNow: 86_400)),
            Self.announcement(id: "no-end", expire: nil)
        ])
        let viewModel = AnnouncementsViewModel(
            repository: repository,
            syncService: AnnouncementSyncService(
                clientProvider: { _ in throw AnnouncementFilterTestError.noNetwork },
                repository: repository
            ),
            sessionStateRepository: StubSessionStateRepository(orgId: Self.orgId)
        )

        await viewModel.load()

        guard case let .loaded(shown) = viewModel.viewState else {
            return XCTFail("expected a loaded list, got \(viewModel.viewState)")
        }
        XCTAssertEqual(Set(shown.map(\.id)), ["valid", "no-end"])
    }

    func test_firstLoadWithoutNetwork_isAnError_notAnEmptyList() async {
        let viewModel = Self.offlineViewModel(operations: StubSyncOperations(lastSuccessAt: nil))
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .error("feat.announcements.error.network"))
    }

    func test_emptyListOfAnEarlierSync_staysEmptyWithoutNetwork() async {
        let viewModel = Self.offlineViewModel(operations: StubSyncOperations(lastSuccessAt: Date()))
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .loaded([]))
    }

    func test_abandonedRefresh_keepsTheListOnScreen() async {
        let repository = StubAnnouncementRepository(announcements: [])
        let viewModel = AnnouncementsViewModel(
            repository: repository,
            syncService: AnnouncementSyncService(
                clientProvider: { _ in throw CancellationError() }, repository: repository
            ),
            sessionStateRepository: StubSessionStateRepository(orgId: Self.orgId),
            seminarId: "c1"
        )
        viewModel.viewState = .loaded([])

        await viewModel.load()

        XCTAssertEqual(viewModel.viewState, .loaded([]))
    }

    private static func offlineViewModel(operations: StubSyncOperations) -> AnnouncementsViewModel {
        let repository = StubAnnouncementRepository(announcements: [])
        return AnnouncementsViewModel(
            repository: repository,
            syncService: AnnouncementSyncService(
                clientProvider: { _ in throw AnnouncementFilterTestError.noNetwork },
                repository: repository
            ),
            sessionStateRepository: StubSessionStateRepository(orgId: Self.orgId),
            syncOperationRepository: operations
        )
    }
}

private enum AnnouncementFilterTestError: Error {
    case noNetwork
}

private actor StubAnnouncementRepository: AnnouncementRepository {
    private let announcements: [Announcement]

    init(announcements: [Announcement]) {
        self.announcements = announcements
    }

    func upsert(_: Announcement) async throws {}
    func upsertAll(_: [Announcement]) async throws {}
    func find(id: String, orgId _: String) async throws -> Announcement? {
        self.announcements.first { $0.id == id }
    }

    func all(forOrgId _: String) async throws -> [Announcement] {
        self.announcements
    }

    func forSeminar(_: String, orgId _: String) async throws -> [Announcement] {
        self.announcements
    }

    func delete(id _: String, orgId _: String) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
    func reconcileAll(_: [Announcement], orgId _: String) async throws {}
}

private actor StubSessionStateRepository: SessionStateRepository {
    private let orgId: String

    init(orgId: String) {
        self.orgId = orgId
    }

    func loadCurrentSession() async throws -> SessionState? {
        SessionState(orgId: self.orgId, loggedInAt: Date(), lastForegroundAt: Date(), orgSnapshot: Data())
    }

    func save(_: SessionState) async throws {}
    func updateLastForegroundAt(_: Date) async throws {}
    func updateLastBackgroundedAt(_: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_: Date) async throws {}
    func clearCurrentSession() async throws {}
}

private actor StubSyncOperations: SyncOperationRepository {
    private let lastSuccessAt: Date?

    init(lastSuccessAt: Date?) {
        self.lastSuccessAt = lastSuccessAt
    }

    func find(orgId: String, resource: SyncResource) async throws -> SyncOperation? {
        self.lastSuccessAt.map {
            SyncOperation(orgId: orgId, resource: resource, lastSuccessAt: $0, lastAttemptAt: $0)
        }
    }

    func all(forOrgId _: String) async throws -> [SyncOperation] {
        []
    }

    func upsert(_: SyncOperation) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}
