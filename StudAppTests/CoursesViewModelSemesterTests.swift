//
//  CoursesViewModelSemesterTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Switching the semester while courses load: the list always belongs to
//  the semester the picker names.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class CoursesViewModelSemesterTests: XCTestCase {
    private let orgId = "courses-vm-tests"

    override func setUp() async throws {
        CannedServer.reset()
    }

    override func tearDown() async throws {
        CannedServer.reset()
        DeviceTraces.removeTenantKeys(from: .standard)
    }

    func test_semesterChosenDuringALoad_showsItsOwnCourses() async {
        CannedServer.respond(Self.server)
        CannedServer.hold("filter[semester]=s1")
        let viewModel = self.makeViewModel()
        let first = Task { await viewModel.loadCourses() }
        await CannedServer.waitForRequest(containing: "filter[semester]=s1")

        await viewModel.selectSemester("s2")
        XCTAssertEqual(self.courseIds(viewModel), ["course-s2"])
        CannedServer.release("filter[semester]=s1")
        await first.value

        XCTAssertEqual(viewModel.selectedSemesterId, "s2")
        XCTAssertEqual(self.courseIds(viewModel), ["course-s2"])
    }

    /// The canned semester list names `s1` twice.
    func test_semesterListedTwice_isNoCrash() async {
        CannedServer.respond(Self.server)
        let viewModel = self.makeViewModel()

        await viewModel.loadCourses()

        XCTAssertEqual(viewModel.selectedSemesterId, "s1")
        XCTAssertEqual(self.courseIds(viewModel), ["course-s1"])
    }

    /// The sign-out has emptied the stores by the time the answer arrives.
    func test_signOutDuringALoad_storesNothingAfterwards() async throws {
        CannedServer.respond(Self.server)
        CannedServer.hold("filter[semester]=s1")
        let courses = MemoryCourses()
        let viewModel = self.makeViewModel(courses: courses)
        let load = Task { await viewModel.loadCourses() }
        await CannedServer.waitForRequest(containing: "filter[semester]=s1")

        SessionEpoch.shared.advance()
        CannedServer.release("filter[semester]=s1")
        await load.value

        let stored = try await courses.all(forOrgId: self.orgId)
        XCTAssertTrue(stored.isEmpty)
    }

    func test_signOutDuringTheColourSync_remembersNoCourse() async {
        CannedServer.respond(Self.server)
        CannedServer.hold("/course-memberships")
        let viewModel = self.makeViewModel()
        let load = Task { await viewModel.loadCourses() }
        await CannedServer.waitForRequest(containing: "/course-memberships")

        SessionEpoch.shared.advance()
        CannedServer.release("/course-memberships")
        await load.value

        let remembered = UserDefaults.standard.dictionaryRepresentation().keys.filter { $0.hasPrefix("colorSync.") }
        XCTAssertEqual(remembered, [])
    }

    /// The colours are asked for again a day after the last time, also while
    /// the app keeps running.
    func test_colourSync_runsAgainOnceItsEntryExpired() async throws {
        CannedServer.respond(Self.server)
        let viewModel = self.makeViewModel()
        await viewModel.loadCourses()
        let key = try XCTUnwrap(
            UserDefaults.standard.dictionaryRepresentation().keys.first { $0.hasPrefix("colorSync.") }
        )
        defer { UserDefaults.standard.removeObject(forKey: key) }
        try UserDefaults.standard.set(
            JSONEncoder().encode(["course-s1": Date(timeIntervalSinceNow: -25 * 60 * 60)]), forKey: key
        )

        await viewModel.loadCourses()

        let data = try XCTUnwrap(UserDefaults.standard.data(forKey: key))
        let probed = try JSONDecoder().decode([String: Date].self, from: data)
        XCTAssertGreaterThan(try XCTUnwrap(probed["course-s1"]), Date(timeIntervalSinceNow: -60))
    }

    // MARK: - Fixtures

    private nonisolated static func server(_ request: URLRequest) -> CannedServer.Reply {
        let text = CannedServer.text(request)
        if text.contains("/semesters") {
            return .init(json: """
            {"data":[\(self.semester("s1", isCurrent: true)),\(self.semester("s1", isCurrent: true)),
            \(self.semester("s2", isCurrent: false))]}
            """)
        }
        if text.contains("/users/me") {
            return .init(
                json: #"{"data":{"type":"users","id":"u1","attributes":{"username":"u","formatted-name":"U"}}}"#
            )
        }
        for id in ["s1", "s2"] where text.contains("filter[semester]=\(id)") {
            return .init(json: """
            {"data":[{"type":"courses","id":"course-\(id)","attributes":{"title":"Kurs \(id)","course-type":1}}]}
            """)
        }
        return .init()
    }

    private nonisolated static func semester(_ id: String, isCurrent: Bool) -> String {
        """
        {"type":"semesters","id":"\(id)","attributes":{"title":"\(id)","token":"","start":"2026-10-01T00:00:00+02:00",
        "end":"2027-03-31T23:59:59+02:00","start-of-lectures":"2026-10-12T00:00:00+02:00",
        "end-of-lectures":"2027-02-05T23:59:59+01:00","visible":true,"is-current":\(isCurrent)}}
        """
    }

    private func courseIds(_ viewModel: CoursesViewModel) -> [String] {
        if case let .loaded(courses) = viewModel.viewState { return courses.map(\.id) }
        return []
    }

    private func makeViewModel(courses: MemoryCourses = MemoryCourses()) -> CoursesViewModel {
        CoursesViewModel(
            courseRepository: courses,
            semesterRepository: MemorySemesters(),
            jsonApiClientFactory: CannedClientFactory.make(orgId: self.orgId),
            sessionStateRepository: StubSession(orgId: self.orgId)
        )
    }
}

private actor MemoryCourses: CourseRepository {
    private var courses: [Course] = []

    func upsert(_ course: Course) async throws {
        self.courses.removeAll { $0.id == course.id }
        self.courses.append(course)
    }

    func upsertAll(_ courses: [Course]) async throws {
        for course in courses {
            try await self.upsert(course)
        }
    }

    func find(id: String, orgId _: String) async throws -> Course? {
        self.courses.first { $0.id == id }
    }

    func all(forOrgId _: String) async throws -> [Course] {
        self.courses
    }

    func forSemester(_ semesterId: String, orgId _: String) async throws -> [Course] {
        self.courses.filter { $0.semesterId == semesterId }
    }

    func replaceAllForSemester(_ semesterId: String, orgId _: String, with courses: [Course]) async throws {
        self.courses.removeAll { $0.semesterId == semesterId }
        self.courses += courses
    }

    func updateColorGroup(_: Int, id _: String, orgId _: String) async throws {}

    func deleteAll(forOrgId _: String) async throws {
        self.courses.removeAll()
    }
}

private actor MemorySemesters: SemesterRepository {
    private var semesters: [Semester] = []

    func upsert(_ semester: Semester) async throws {
        self.semesters.append(semester)
    }

    func upsertAll(_ semesters: [Semester]) async throws {
        self.semesters = semesters
    }

    func find(id: String, orgId _: String) async throws -> Semester? {
        self.semesters.first { $0.id == id }
    }

    func all(forOrgId _: String) async throws -> [Semester] {
        self.semesters
    }

    func current(forOrgId _: String) async throws -> Semester? {
        self.semesters.first(where: \.isCurrent)
    }

    func deleteAll(forOrgId _: String) async throws {
        self.semesters.removeAll()
    }
}
