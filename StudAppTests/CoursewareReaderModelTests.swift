//
//  CoursewareReaderModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The reader's page flow: locked and task pages are never
//  loaded, 403/404 reload the tree, stale content is marked, a 401 shows
//  no old state; plus the card decision and the file limits.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class CoursewareReaderModelTests: XCTestCase {
    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var pages: [String] = []
        private var trees = 0

        func page(_ id: String) {
            self.lock.lock()
            self.pages.append(id)
            self.lock.unlock()
        }

        func tree() {
            self.lock.lock()
            self.trees += 1
            self.lock.unlock()
        }

        var pageIds: [String] {
            self.lock.lock()
            defer { self.lock.unlock() }
            return self.pages
        }

        var treeCount: Int {
            self.lock.lock()
            defer { self.lock.unlock() }
            return self.trees
        }
    }

    static let context = CoursewareContext(
        orgId: "o",
        courseId: "a07535cf2f8a72df33c12ddfa4b53dde",
        jsonApiBaseUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
        webRoot: URL(string: "https://studip.example.org/"),
        offersBlubber: false
    )

    static let unit = CoursewareUnit(id: "1", position: 0, rootElementId: "1", title: "Einheit")

    nonisolated static let tree = CoursewareTree(
        root: CoursewareNode(id: "1", parentId: nil, title: "Einheit", position: 0),
        descendants: [
            CoursewareNode(id: "2", parentId: "1", title: "Kapitel", position: 0),
            CoursewareNode(id: "3", parentId: "2", title: "Gesperrt", position: 0, canVisit: false),
            CoursewareNode(id: "4", parentId: "1", title: "Aufgabe", position: 1, purpose: .task)
        ]
    )

    private func model(
        calls: Calls,
        page: @escaping @Sendable (String) throws -> CoursewareLoaded<CoursewarePage>
    ) -> CoursewareReaderModel {
        CoursewareReaderModel(
            context: Self.context,
            unit: Self.unit,
            loadTree: {
                calls.tree()
                return CoursewareLoaded(value: Self.tree, isStale: false)
            },
            loadPage: { id in
                calls.page(id)
                return try page(id)
            }
        )
    }

    private nonisolated static func page(_ id: String, canVisit: Bool = true) -> CoursewarePage {
        CoursewarePage(id: id, title: "Seite \(id)", canVisit: canVisit, containers: [])
    }

    func test_start_loadsTreeThenRoot() async {
        let calls = Calls()
        let model = self.model(calls: calls) { CoursewareLoaded(value: Self.page($0), isStale: false) }
        await model.start()
        XCTAssertEqual(calls.treeCount, 1)
        XCTAssertEqual(calls.pageIds, ["1"])
        XCTAssertEqual(model.pageState, .loaded(Self.page("1"), isStale: false))
        XCTAssertEqual(model.next?.id, "2")
        XCTAssertEqual(model.children.map(\.id), ["2", "4"])
        XCTAssertEqual(
            model.webURL?.absoluteString,
            "https://studip.example.org/dispatch.php/course/courseware/courseware/1?cid=a07535cf2f8a72df33c12ddfa4b53dde#/structural_element/1"
        )
    }

    func test_lockedAndTaskPages_areNeverLoaded() async {
        let calls = Calls()
        let model = self.model(calls: calls) { CoursewareLoaded(value: Self.page($0), isStale: false) }
        await model.start()
        await model.open("3")
        XCTAssertEqual(model.pageState, .locked)
        await model.open("4")
        XCTAssertEqual(model.pageState, .task)
        XCTAssertEqual(calls.pageIds, ["1"])
    }

    func test_pageThatReportsCanVisitFalse_isShownLocked() async {
        let calls = Calls()
        let model = self.model(calls: calls) { CoursewareLoaded(value: Self.page($0, canVisit: false), isStale: false) }
        await model.start()
        XCTAssertEqual(model.pageState, .locked)
    }

    func test_staleCopy_isMarked() async {
        let calls = Calls()
        let model = self.model(calls: calls) { CoursewareLoaded(value: Self.page($0), isStale: true) }
        await model.start()
        XCTAssertEqual(model.pageState, .loaded(Self.page("1"), isStale: true))
    }

    func test_unavailablePage_showsMessage_andReloadsTheTree() async {
        let calls = Calls()
        let model = self.model(calls: calls) { id in
            if id == "2" { throw JsonApiError(status: 404) }
            return CoursewareLoaded(value: Self.page(id), isStale: false)
        }
        await model.start()
        await model.open("2")
        XCTAssertEqual(model.pageState, .unavailable)
        XCTAssertEqual(calls.treeCount, 2)
    }

    func test_unauthorized_isAnErrorWithoutOldState() async {
        let calls = Calls()
        let model = self.model(calls: calls) { _ in throw JsonApiError(status: 401) }
        await model.start()
        XCTAssertEqual(model.pageState, .failed(.unauthorized))
    }

    func test_previousAndNext_followTheTree() async {
        let calls = Calls()
        let model = self.model(calls: calls) { CoursewareLoaded(value: Self.page($0), isStale: false) }
        await model.start()
        await model.open("2")
        XCTAssertEqual(model.previous?.id, "1")
        XCTAssertEqual(model.next?.id, "3")
        XCTAssertEqual(model.ancestors.map(\.id), ["1"])
    }

    // MARK: - Card

    func test_card_needsAVisitableUnit_andOpensASingleUnitDirectly() {
        let locked = CoursewareUnit(id: "1", position: 0, rootElementId: "1", title: "A", rootCanVisit: false)
        let open = CoursewareUnit(id: "2", position: 1, rootElementId: "12", title: "B")
        XCTAssertNil(CoursewareCardModel.entry(for: [], context: Self.context))
        XCTAssertNil(CoursewareCardModel.entry(for: [locked], context: Self.context))
        XCTAssertEqual(CoursewareCardModel.entry(for: [open], context: Self.context), .unit(Self.context, open))
        XCTAssertEqual(CoursewareCardModel.entry(for: [locked, open], context: Self.context), .units(Self.context))
    }

    // MARK: - Files

    private func file(size: Int64, downloadable: Bool = true) -> FileRef {
        FileRef(
            id: String(repeating: "a", count: 32), orgId: "o", folderId: "f", name: "x.mp4",
            filesize: size, mimeType: "video/mp4", isDownloadable: downloadable,
            mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
        )
    }

    func test_fileLimits_andMeteredQuestion() {
        let opener = CoursewareFileOpener(context: Self.context, dependencies: nil)
        opener.decide(file: self.file(size: 151_000_000), kind: .media, isExpensive: false)
        XCTAssertEqual(opener.problem, .tooLarge)
        opener.problem = nil
        opener.decide(file: self.file(size: 10, downloadable: false), kind: .document, isExpensive: false)
        XCTAssertEqual(opener.problem, .needsWeb)
        opener.problem = nil
        opener.decide(file: self.file(size: 60_000_000), kind: .media, isExpensive: true)
        XCTAssertNotNil(opener.pendingConfirmation)
        XCTAssertNil(opener.presented)
        opener.confirmPending()
        XCTAssertEqual(opener.presented?.id, "m-\(String(repeating: "a", count: 32))")
        opener.presented = nil
        opener.decide(file: self.file(size: 60_000_000), kind: .document, isExpensive: false)
        XCTAssertEqual(opener.presented?.id, "d-\(String(repeating: "a", count: 32))")
    }
}
