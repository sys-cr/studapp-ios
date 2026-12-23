//
//  CourseLecturerSearchTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import XCTest

/// When the course search asks Stud.IP for lecturers, how often, and what
/// it then finds.
@MainActor
final class CourseLecturerSearchTests: XCTestCase {
    /// Stands in for Stud.IP: answers with one name per course.
    private actor Server {
        private(set) var asked: [String] = []
        private(set) var mostAtOnce = 0
        private var running = 0
        private var failing: Set<String>

        init(failing: Set<String> = []) {
            self.failing = failing
        }

        func recover() {
            self.failing = []
        }

        func names(_ courseId: String) async -> [String]? {
            self.asked.append(courseId)
            self.running += 1
            self.mostAtOnce = max(self.mostAtOnce, self.running)
            for _ in 0 ..< 20 {
                await Task.yield()
            }
            self.running -= 1
            return self.failing.contains(courseId) ? nil : ["Prof. \(courseId)"]
        }
    }

    private func makeSearch(_ server: Server, typingPause: Duration = .zero) -> CourseLecturerSearch {
        CourseLecturerSearch(typingPause: typingPause) { await server.names($0) }
    }

    func test_asksNothingWithoutASearchOrForAVeryShortOne() async {
        let server = Server()
        let search = self.makeSearch(server)

        XCTAssertNil(search.search("", in: ["a"]))
        XCTAssertNil(search.search(" ab ", in: ["a"]))

        XCTAssertFalse(search.names.isLoading)
        let asked = await server.asked
        XCTAssertEqual(asked, [])
    }

    func test_remembersTheNames() async {
        let server = Server()
        let search = self.makeSearch(server)

        let reading = search.search("love", in: ["a", "b"])
        XCTAssertTrue(search.names.isLoading)
        await reading?.value

        XCTAssertEqual(search.names.byCourse, ["a": ["Prof. a"], "b": ["Prof. b"]])
        XCTAssertFalse(search.names.isLoading)
        XCTAssertNil(search.search("turing", in: ["a", "b"]))
        let asked = await server.asked
        XCTAssertEqual(asked.sorted(), ["a", "b"])
    }

    func test_newerSearchReplacesTheOneStillWaitingForTheTypingPause() async {
        let server = Server()
        let search = self.makeSearch(server, typingPause: .seconds(3_600))

        let first = search.search("lov", in: ["a"])
        let second = search.search("love", in: ["a"])
        await first?.value
        XCTAssertTrue(search.names.isLoading)

        XCTAssertNil(search.search("", in: ["a"]))
        await second?.value
        XCTAssertFalse(search.names.isLoading)
        let asked = await server.asked
        XCTAssertEqual(asked, [])
    }

    func test_asksForAFewCoursesAtATime() async {
        let server = Server()
        let search = self.makeSearch(server)

        await search.search("love", in: (0 ..< 10).map { "c\($0)" })?.value

        XCTAssertEqual(search.names.byCourse.count, 10)
        let mostAtOnce = await server.mostAtOnce
        XCTAssertLessThanOrEqual(mostAtOnce, 3)
    }

    func test_courseThatFailedIsAskedAgain() async {
        let server = Server(failing: ["b"])
        let search = self.makeSearch(server)

        await search.search("love", in: ["a", "b"])?.value
        XCTAssertEqual(Set(search.names.byCourse.keys), ["a"])
        XCTAssertFalse(search.names.isLoading)

        await server.recover()
        await search.search("lovel", in: ["a", "b"])?.value
        XCTAssertEqual(Set(search.names.byCourse.keys), ["a", "b"])
        let asked = await server.asked
        XCTAssertEqual(asked.sorted(), ["a", "b", "b"])
    }

    func test_filterMatchesTheCourseNumber() {
        let course = Course(id: "c1", orgId: "org", title: "Analysis", number: "INF-101")
        let item = CoursesViewModel.makeListItem(from: course, semesterById: [:])
        let courses = SnapshotFixtures.courses + [item]

        XCTAssertEqual(CoursesView.filter(courses, by: "inf-10").map(\.id), ["c1"])
        XCTAssertEqual(CoursesView.filter(courses, by: "INF-202"), [])
    }

    func test_filterMatchesTheLecturersKnownSoFar() {
        let courses = SnapshotFixtures.courses
        let lecturers = [courses[1].id: ["Prof. Dr. Grace Hopper", "Dr. Alan Turing"]]

        XCTAssertEqual(
            CoursesView.filter(courses, by: " turing ", lecturers: lecturers).map(\.id), [courses[1].id]
        )
        XCTAssertEqual(CoursesView.filter(courses, by: "Turing"), [])
        XCTAssertEqual(CoursesView.filter(courses, by: "", lecturers: lecturers), courses)
    }
}
