//
//  CourseCatalogueViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Browsing the directory: a failed level can be loaded again, and only the
//  latest load decides what is on screen.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class CourseCatalogueViewModelTests: XCTestCase {
    override func setUp() async throws {
        CannedServer.reset()
    }

    override func tearDown() async throws {
        CannedServer.reset()
    }

    func test_offlineLevel_loadsOnRetry() async {
        CannedServer.respond { _ in .offline }
        let viewModel = self.makeViewModel()
        await viewModel.loadBrowseLevel()
        XCTAssertEqual(viewModel.browseState, .error(messageKey: "feat.courses.catalogue.browse.error.network"))

        CannedServer.respond(Self.directory)
        await viewModel.loadBrowseLevel()

        XCTAssertEqual(self.nodeNames(viewModel), ["Leaf", "Tree"])
    }

    func test_chosenSemester_survivesAnotherBootstrap_whileTheListHasIt() async {
        let both = [Self.semester("s1", isCurrent: true), Self.semester("s2", isCurrent: false)]
        let viewModel = CourseCatalogueViewModel()
        viewModel.bootstrap(semesters: both)
        XCTAssertEqual(viewModel.selectedSemesterId, "s1")

        await viewModel.selectSemester("s2")
        viewModel.bootstrap(semesters: both)
        XCTAssertEqual(viewModel.selectedSemesterId, "s2")

        viewModel.bootstrap(semesters: [both[0]])
        XCTAssertEqual(viewModel.selectedSemesterId, "s1")
    }

    func test_cancelledLoad_goesBackToIdle() async {
        CannedServer.respond(Self.directory)
        CannedServer.hold("study-areas/root")
        let viewModel = self.makeViewModel()
        let load = Task { await viewModel.loadBrowseLevel() }
        await CannedServer.waitForRequest(containing: "study-areas/root")

        load.cancel()
        await load.value

        XCTAssertEqual(viewModel.browseState, .idle)
    }

    func test_lateAnswerOfAnotherLevel_isDropped() async throws {
        CannedServer.respond(Self.directory)
        let viewModel = self.makeViewModel()
        await viewModel.loadBrowseLevel()
        let leaf = try XCTUnwrap(self.nodes(viewModel).first { $0.name == "Leaf" })

        CannedServer.hold("StudipStudyArea_leaf/courses")
        let open = Task { await viewModel.openBrowseNode(leaf) }
        await CannedServer.waitForRequest(containing: "StudipStudyArea_leaf/courses")
        await viewModel.popBrowseNode()
        CannedServer.release("StudipStudyArea_leaf/courses")
        await open.value

        XCTAssertEqual(self.nodeNames(viewModel), ["Leaf", "Tree"])
    }

    func test_lateAnswerOfThePreviousSemester_isDropped() async throws {
        CannedServer.respond(Self.directory)
        let viewModel = self.makeViewModel()
        await viewModel.loadBrowseLevel()
        let leaf = try XCTUnwrap(self.nodes(viewModel).first { $0.name == "Leaf" })

        CannedServer.hold("courses?filter[semester]=s1")
        let open = Task { await viewModel.openBrowseNode(leaf) }
        await CannedServer.waitForRequest(containing: "courses?filter[semester]=s1")
        await await viewModel.selectSemester("s2")
        CannedServer.release("courses?filter[semester]=s1")
        await open.value

        XCTAssertEqual(viewModel.selectedSemesterId, "s2")
        XCTAssertEqual(self.nodeNames(viewModel), ["Leaf", "Tree"])
    }

    /// The search a semester change starts is not the one that typing cancels.
    func test_lateSearchForAnEarlierText_isDropped() async {
        CannedServer.respond(Self.directory)
        let viewModel = self.makeViewModel()
        await viewModel.loadBrowseLevel()
        viewModel.searchText = "Algebra"
        CannedServer.hold("[q]=Algebra")
        let change = Task { await await viewModel.selectSemester("s2") }
        await CannedServer.waitForRequest(containing: "[q]=Algebra")

        viewModel.searchText = "Botanik"
        await viewModel.runSearchImmediate(query: "Botanik")
        CannedServer.release("[q]=Algebra")
        await change.value

        XCTAssertEqual(viewModel.searchState, .empty(query: "Botanik"))
    }

    func test_lateSearch_afterClearingTheField_isDropped() async {
        CannedServer.respond(Self.directory)
        let viewModel = self.makeViewModel()
        await viewModel.loadBrowseLevel()
        viewModel.searchText = "Algebra"
        CannedServer.hold("[q]=Algebra")
        let change = Task { await await viewModel.selectSemester("s2") }
        await CannedServer.waitForRequest(containing: "[q]=Algebra")

        viewModel.searchText = ""
        viewModel.runSearchDebounced()
        CannedServer.release("[q]=Algebra")
        await change.value

        XCTAssertEqual(viewModel.searchState, .idle)
    }

    // MARK: - Fixtures

    private nonisolated static func directory(_ request: URLRequest) -> CannedServer.Reply {
        let text = CannedServer.text(request)
        if text.contains("study-areas/root/children") {
            return .init(json: """
            {"data":[
              {"type":"study-areas","id":"tree","attributes":{"id":"tree","name":"Tree","has-children":true}},
              {"type":"study-areas","id":"leaf","attributes":{"id":"leaf","name":"Leaf","has-children":false}}
            ]}
            """)
        }
        if text.contains("courseinfo") { return .init(status: 404, json: #"{"errors":[{"status":"404"}]}"#) }
        return .init()
    }

    private func nodes(_ viewModel: CourseCatalogueViewModel) -> [StudyAreaNode] {
        if case let .nodes(nodes) = viewModel.browseState { return nodes }
        return []
    }

    private func nodeNames(_ viewModel: CourseCatalogueViewModel) -> [String] {
        self.nodes(viewModel).map(\.name)
    }

    private func makeViewModel() -> CourseCatalogueViewModel {
        let viewModel = CourseCatalogueViewModel()
        let client = CannedServer.client()
        viewModel.bootstrap(
            semesters: [Self.semester("s1", isCurrent: true), Self.semester("s2", isCurrent: false)],
            clientProvider: { _ in client },
            orgIdProvider: { "org" }
        )
        return viewModel
    }

    private static func semester(_ id: String, isCurrent: Bool) -> Semester {
        Semester(
            id: id, orgId: "org", title: id, start: Date(timeIntervalSince1970: 1_600_000_000),
            end: Date(timeIntervalSince1970: 1_610_000_000),
            startOfLectures: Date(timeIntervalSince1970: 1_600_000_000),
            endOfLectures: Date(timeIntervalSince1970: 1_610_000_000), isCurrent: isCurrent
        )
    }
}
