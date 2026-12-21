//
//  EventSyncUserEventsTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The event sync reads the app-connect calendar route where the discovery
//  announces it: two-week windows instead of the personal feed plus one feed
//  per course, colours handed on, and the core path again when the route is
//  gone.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class EventSyncUserEventsTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let now = Date(timeIntervalSince1970: 1_793_000_000)

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Windows

    func test_windowStarts_coverTwoWeeksBackAndTwentySixAhead() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let starts = EventSyncService.userEventsWindowStarts(now: Self.now, past: 1, future: 13, calendar: calendar)
        let today = calendar.startOfDay(for: Self.now)
        XCTAssertEqual(starts.count, 14)
        XCTAssertEqual(starts[1], today, "the second window starts at today's midnight")
        XCTAssertEqual(starts[0], today.addingTimeInterval(-EventSyncService.userEventsWindowStep))
        for (earlier, later) in zip(starts, starts.dropFirst()) {
            XCTAssertLessThan(
                later.timeIntervalSince(earlier),
                UserEventsCapability.windowLength,
                "consecutive windows overlap, so no gap opens between them"
            )
        }
        let reach = starts[starts.count - 1].addingTimeInterval(UserEventsCapability.windowLength)
        XCTAssertGreaterThanOrEqual(reach.timeIntervalSince(today), 26 * 7 * 86_400 - 13 * 3_600)
    }

    // MARK: - Feature on

    func test_announced_readsTheCalendarRoute_insteadOfTheCoreFeeds() async throws {
        let server = CalendarServer(firstWindowItems: [
            Self.courseEvent(id: "d-1", color: 4),
            Self.personalEvent(id: "p-1")
        ])
        server.install()
        let repo = FaultEventRepository()
        let colors = LockedValue<[String: Int]>([:])
        let service = self.makeService(repo: repo, enabled: true, colors: colors)

        await service.syncAggregated(orgId: "org")

        let paths = server.paths
        XCTAssertFalse(paths.contains { $0.hasSuffix("/users/u-1/events") }, "the personal core feed is not read")
        XCTAssertFalse(paths.contains { $0.hasSuffix("/users/u-1/courses") }, "no per-course fan-out")
        XCTAssertEqual(server.timestamps.count, 14, "one request per window")
        XCTAssertEqual(Set(server.timestamps).count, 14)

        let stored = try await repo.all(forOrgId: "org")
        XCTAssertEqual(Set(stored.map(\.id)), ["d-1", "p-1"])
        let course = try XCTUnwrap(stored.first { $0.id == "d-1" })
        XCTAssertEqual(course.courseId, "c-1")
        XCTAssertTrue(course.isCancelled)
        XCTAssertNil(stored.first { $0.id == "p-1" }?.courseId, "a personal entry belongs to no course")
        XCTAssertEqual(colors.value, ["c-1": 4])
    }

    func test_allWindowsAnswered_dropsRowsTheRouteNoLongerHas() async throws {
        CalendarServer(firstWindowItems: [Self.personalEvent(id: "p-1")]).install()
        let repo = FaultEventRepository()
        try await repo.upsert(Self.storedEvent(id: "gone"))
        let service = self.makeService(repo: repo, enabled: true)

        await service.syncAggregated(orgId: "org")

        let ids = try await repo.all(forOrgId: "org").map(\.id)
        XCTAssertEqual(ids, ["p-1"])
    }

    func test_oneWindowFails_keepsTheOtherRows() async throws {
        CalendarServer(firstWindowItems: [Self.personalEvent(id: "p-1")], failingWindowIndex: 5).install()
        let repo = FaultEventRepository()
        try await repo.upsert(Self.storedEvent(id: "kept"))
        let service = self.makeService(repo: repo, enabled: true)

        await service.syncAggregated(orgId: "org")

        let ids = try await Set(repo.all(forOrgId: "org").map(\.id))
        XCTAssertEqual(ids, ["kept", "p-1"], "an incomplete answer only adds")
    }

    func test_userFeedOnly_readsTheWindowStartingToday() async {
        let server = CalendarServer(firstWindowItems: [])
        server.install()
        let service = self.makeService(repo: FaultEventRepository(), enabled: true)

        await service.syncUserFeedOnly(orgId: "org")

        let today = Calendar.current.startOfDay(for: Self.now)
        XCTAssertEqual(server.timestamps, [Int(today.timeIntervalSince1970)])
        XCTAssertFalse(server.paths.contains { $0.hasSuffix("/users/u-1/events") })
    }

    // MARK: - Fallback

    func test_routeAnswers404_fallsBackToTheCoreFeedsForThisRun() async throws {
        let server = CalendarServer(firstWindowItems: [], routeStatus: 404, routeCode: "app-connect-feature-off")
        server.install()
        let repo = FaultEventRepository()
        let service = self.makeService(repo: repo, enabled: true)

        await service.syncAggregated(orgId: "org")

        XCTAssertTrue(server.paths.contains { $0.hasSuffix("/users/u-1/events") })
        XCTAssertTrue(server.paths.contains { $0.hasSuffix("/users/u-1/courses") })
        let ids = try await repo.all(forOrgId: "org").map(\.id)
        XCTAssertEqual(ids, ["core-1"], "the core feed filled the store")
    }

    func test_routeAnswers404WithoutCode_fallsBack() async throws {
        let server = CalendarServer(firstWindowItems: [], routeStatus: 404, routeCode: nil)
        server.install()
        let repo = FaultEventRepository()

        await self.makeService(repo: repo, enabled: true).syncUserFeedOnly(orgId: "org")

        XCTAssertTrue(server.paths.contains { $0.hasSuffix("/users/u-1/events") })
        let ids = try await repo.all(forOrgId: "org").map(\.id)
        XCTAssertEqual(ids, ["core-1"])
    }

    func test_routeAnswers401AfterTheRefresh_fallsBack() async throws {
        let server = CalendarServer(firstWindowItems: [], routeStatus: 401, routeCode: "app-connect-sign-in-required")
        server.install()
        let refreshes = LockedValue(0)
        let repo = FaultEventRepository()
        let service = self.makeService(repo: repo, enabled: true, onUnauthorized: { refreshes.mutate { $0 += 1 } })

        await service.syncAggregated(orgId: "org")

        XCTAssertGreaterThan(refreshes.value, 0, "the token is refreshed before the route counts as gone")
        XCTAssertTrue(server.paths.contains { $0.hasSuffix("/users/u-1/events") })
        let ids = try await repo.all(forOrgId: "org").map(\.id)
        XCTAssertEqual(ids, ["core-1"])
    }

    func test_routeRefusesWithAnotherError_doesNotFallBack() async throws {
        let server = CalendarServer(firstWindowItems: [], routeStatus: 400, routeCode: "app-connect-invalid-page")
        server.install()
        let repo = FaultEventRepository()

        await self.makeService(repo: repo, enabled: true).syncAggregated(orgId: "org")

        XCTAssertFalse(server.paths.contains { $0.hasSuffix("/users/u-1/events") })
        let ids = try await repo.all(forOrgId: "org").map(\.id)
        XCTAssertTrue(ids.isEmpty)
    }

    // MARK: - Feature off

    func test_notAnnounced_neverCallsTheRoute() async throws {
        let server = CalendarServer(firstWindowItems: [Self.personalEvent(id: "p-1")])
        server.install()
        let repo = FaultEventRepository()

        await self.makeService(repo: repo, enabled: false).syncAggregated(orgId: "org")

        XCTAssertTrue(server.timestamps.isEmpty)
        XCTAssertTrue(server.paths.contains { $0.hasSuffix("/users/u-1/events") })
        let ids = try await repo.all(forOrgId: "org").map(\.id)
        XCTAssertEqual(ids, ["core-1"])
    }

    // MARK: - Helpers

    private func makeService(
        repo: FaultEventRepository,
        enabled: Bool,
        colors: LockedValue<[String: Int]>? = nil,
        onUnauthorized: (@Sendable () async throws -> Void)? = nil
    ) -> EventSyncService {
        let client = JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: onUnauthorized,
            session: MockURLProtocol.makeSession()
        )
        return EventSyncService(
            clientProvider: { _ in client },
            repository: repo,
            now: { Self.now },
            sessionEpoch: SessionEpoch(),
            userEventsEnabled: { _ in enabled },
            onCourseColorGroups: { groups, _ in colors?.mutate { $0.merge(groups) { _, new in new } } }
        )
    }

    private static func storedEvent(id: String) -> Event {
        Event(
            id: id, orgId: "org", courseId: nil, title: "x", descriptionHtml: "", descriptionPlain: "",
            location: nil, categories: [], start: self.now, end: self.now, mkdate: self.now, chdate: self.now
        )
    }

    static func courseEvent(id: String, color: Int) -> String {
        """
        {"type":"course-events","id":"\(id)","attributes":{"title":"Mathematik I","description":"",
         "start":"2026-11-02T10:15:00+01:00","end":"2026-11-02T11:45:00+01:00","type":1,"categories":"Sitzung",
         "location":"Raum 1","is-cancelled":true,"color":\(color),"mkdate":"2026-10-01T10:00:00+02:00",
         "chdate":"2026-10-01T10:00:00+02:00","recurrence":""},
         "relationships":{"owner":{"data":{"type":"courses","id":"c-1"}}}}
        """
    }

    static func personalEvent(id: String) -> String {
        """
        {"type":"calendar-events","id":"\(id)","attributes":{"title":"Lerngruppe","description":"",
         "start":"2026-11-03T16:00:00+01:00","end":"2026-11-03T17:00:00+01:00","categories":"",
         "location":"Bibliothek","mkdate":"2026-10-01T10:00:00+02:00","chdate":"2026-10-01T10:00:00+02:00",
         "recurrence":""},
         "relationships":{"owner":{"data":{"type":"users","id":"u-1"}}}}
        """
    }
}

/// Mock Stud.IP with the calendar route and the core feeds. The route answers
/// `firstWindowItems` for the window that starts today and nothing for the
/// others, `500` for the window at `failingWindowIndex`, or `routeStatus` for
/// every window; the core personal feed holds one entry, the course list is
/// empty.
private final class CalendarServer: @unchecked Sendable {
    private let firstWindowItems: [String]
    private let routeStatus: Int
    private let routeCode: String?
    private let failingWindowIndex: Int?
    private let lock = NSLock()
    private var recordedPaths: [String] = []
    private var recordedTimestamps: [Int] = []

    init(firstWindowItems: [String], routeStatus: Int = 200, routeCode: String? = nil, failingWindowIndex: Int? = nil) {
        self.firstWindowItems = firstWindowItems
        self.routeStatus = routeStatus
        self.routeCode = routeCode
        self.failingWindowIndex = failingWindowIndex
    }

    var paths: [String] {
        self.lock.withLock { self.recordedPaths }
    }

    /// `filter[timestamp]` of every calendar-route request, in order of start.
    var timestamps: [Int] {
        self.lock.withLock { self.recordedTimestamps.sorted() }
    }

    func install() {
        MockURLProtocol.handler = { [self] request in try self.answer(request) }
    }

    private func answer(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        let url = try XCTUnwrap(request.url)
        let path = url.path
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        self.lock.withLock { self.recordedPaths.append(path) }
        if path.hasSuffix("/app-connect/user-events") {
            return self.calendarRoute(url: url, query: query)
        }
        if path.hasSuffix("/users/me") {
            return Self.json(url, #"{"data":{"type":"users","id":"u-1","attributes":{"username":"x"}}}"#)
        }
        if path.hasSuffix("/users/u-1/events") {
            let event = EventSyncUserEventsTests.personalEvent(id: "core-1")
            return Self.json(url, #"{"data":["# + event + #"],"links":{"next":null}}"#)
        }
        return Self.json(url, #"{"data":[],"links":{"next":null}}"#)
    }

    private func calendarRoute(url: URL, query: [URLQueryItem]) -> (HTTPURLResponse, Data) {
        guard self.routeStatus == 200 else {
            let code = self.routeCode.map { #","code":"\#($0)""# } ?? ""
            return (
                MockURLProtocol.jsonApiResponse(url: url, status: self.routeStatus),
                Data(#"{"errors":[{"status":"\#(self.routeStatus)"\#(code)}]}"#.utf8)
            )
        }
        let timestamp = query.first { $0.name == "filter[timestamp]" }?.value.flatMap(Int.init) ?? -1
        self.lock.withLock { self.recordedTimestamps.append(timestamp) }
        let windowIndex = Self.windowStarts.firstIndex(of: timestamp)
        if let failingWindowIndex, windowIndex == failingWindowIndex {
            return (
                MockURLProtocol.jsonApiResponse(url: url, status: 500),
                Data(#"{"errors":[{"status":"500"}]}"#.utf8)
            )
        }
        let items = windowIndex == Self.todayWindowIndex ? self.firstWindowItems : []
        let body = #"{"data":["# + items.joined(separator: ",")
            + #"],"meta":{"page":{"offset":0,"limit":100,"total":\#(items.count)}}}"#
        return Self.json(url, body)
    }

    /// Window starts of the full aggregation at the tests' fixed `now`.
    private static let windowStarts = EventSyncService.userEventsWindowStarts(
        now: Date(timeIntervalSince1970: 1_793_000_000),
        past: EventSyncService.userEventsPastWindows,
        future: EventSyncService.userEventsFutureWindows,
        calendar: .current
    ).map { Int($0.timeIntervalSince1970) }

    /// The window that starts today – the only one the user-feed pull reads.
    private static let todayWindowIndex = EventSyncService.userEventsPastWindows

    private static func json(_ url: URL, _ body: String) -> (HTTPURLResponse, Data) {
        (MockURLProtocol.jsonApiResponse(url: url), Data(body.utf8))
    }
}
