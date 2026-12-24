//
//  CourseSchedulePlanViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The schedule plan of a course that was never loaded says so when the
//  server cannot be reached, instead of claiming there are no sessions.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class CourseSchedulePlanViewModelTests: XCTestCase {
    func test_firstLoadWithoutNetwork_isAnError() async {
        let viewModel = self.makeViewModel(events: [])
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .error("feat.courses.schedule_plan.error.network"))
    }

    func test_storedSessions_stayWithoutNetwork() async {
        let event = Event(
            id: "e1", orgId: "org", courseId: "c1", title: "Sitzung", start: Date(), end: Date(),
            mkdate: Date(), chdate: Date()
        )
        let viewModel = self.makeViewModel(events: [event])
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .loaded([event]))
    }

    private func makeViewModel(events: [Event]) -> CourseSchedulePlanViewModel {
        let repository = FixedEvents(events)
        return CourseSchedulePlanViewModel(
            courseId: "c1",
            eventRepository: repository,
            eventSyncService: EventSyncService(
                clientProvider: { _ in throw URLError(.notConnectedToInternet) }, repository: repository
            ),
            sessionStateRepository: StubSession(orgId: "org")
        )
    }
}

private actor FixedEvents: EventRepository {
    private let events: [Event]

    init(_ events: [Event]) {
        self.events = events
    }

    func upsert(_: Event) async throws {}
    func upsertAll(_: [Event]) async throws {}
    func reconcileAll(_: [Event], orgId _: String) async throws {}

    func find(id: String, orgId _: String) async throws -> Event? {
        self.events.first { $0.id == id }
    }

    func all(forOrgId _: String) async throws -> [Event] {
        self.events
    }

    func inRange(_: ClosedRange<Date>, orgId _: String) async throws -> [Event] {
        self.events
    }

    func forCourse(_: String, orgId _: String) async throws -> [Event] {
        self.events
    }

    func deleteAll(forOrgId _: String) async throws {}
}
