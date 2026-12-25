//
//  ForumSnapshotTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpUI
import SwiftUI
import XCTest

/// Reference renders of the forum. Postings are left out: their bodies are
/// web views, which render after the picture is taken.
@MainActor
final class ForumSnapshotTests: XCTestCase {
    /// Pinned, closed, unread and typed discussions. The first title holds
    /// Markdown, which has to appear as typed.
    func testList() {
        assertSnapshotMatrix("forum_list") {
            NavigationStack {
                ForumDiscussionsView(
                    viewModel: ForumDiscussionsViewModel(initialState: .loaded(Self.discussions)),
                    onSelect: { _ in },
                    webForumURL: nil
                )
            }
        }
    }

    func testSearchWithoutMatch() {
        let viewModel = ForumDiscussionsViewModel(initialState: .loaded(Self.discussions))
        viewModel.searchText = "Mensa"
        assertSnapshotMatrix("forum_list_no_match") {
            NavigationStack {
                ForumDiscussionsView(viewModel: viewModel, onSelect: { _ in }, webForumURL: nil)
            }
        }
    }

    /// The error offers the web forum next to the retry.
    func testError() {
        assertSnapshotMatrix("forum_error") {
            NavigationStack {
                ForumDiscussionsView(
                    viewModel: ForumDiscussionsViewModel(initialState: .error("feat.forum.error.network")),
                    onSelect: { _ in },
                    webForumURL: URL(string: "https://hs.example")
                )
            }
        }
    }

    /// A closed discussion says so in the composer's place, below a title
    /// that must not turn into a link.
    func testClosedDiscussion() {
        assertSnapshotMatrix("forum_discussion_closed") {
            NavigationStack {
                ForumDiscussionView(
                    viewModel: ForumDiscussionViewModel(
                        discussion: Self.discussion("[Blatt 3](https://example.org)", closed: true),
                        initialState: .loaded([])
                    ),
                    webForumURL: nil
                )
            }
        }
    }

    func testOverview() {
        self.assertOverview("forum_overview", ForumOverviewViewModel(
            state: .loaded, discussions: Self.discussions, titles: ["c1": "Analysis II"], webOnlyCount: 2
        ))
    }

    func testOverviewWithoutSubscriptions() {
        let viewModel = ForumOverviewViewModel(state: .loaded, discussions: Self.discussions, webOnlyCount: 1)
        viewModel.scope = .subscribed
        self.assertOverview("forum_overview_empty", viewModel)
    }

    func testOverviewWebOnly() {
        self.assertOverview("forum_overview_web_only", ForumOverviewViewModel(state: .webOnly))
    }

    /// The home widget: the three latest discussions, the unread one marked,
    /// a long title and course cut short, and below it the widget without any
    /// and without an answer.
    func testHomeWidget() {
        let models = [
            ForumOverviewViewModel(
                state: .loaded,
                discussions: [
                    Self.discussion("Frage zu Blatt 3", postings: 12, unread: 3, hours: 2),
                    Self.discussion(
                        "Wer sucht noch eine Lerngruppe für die Klausur im Februar?", courseId: "c2", hours: 30
                    ),
                    Self.discussion("Regeln für dieses Forum", hours: 400),
                    Self.discussion("Die vierte bleibt weg", hours: 500)
                ],
                titles: ["c1": "Analysis II", "c2": "Einführung in die Literaturwissenschaft des Mittelalters"]
            ),
            ForumOverviewViewModel(state: .loaded),
            ForumOverviewViewModel(state: .error)
        ]
        assertSnapshotMatrix("home_forum") {
            // Scrolls like the home tab, so large text keeps its full height.
            ScrollView {
                VStack(spacing: Spacing.l) {
                    ForEach(models.indices, id: \.self) { index in
                        ForumHomeWidget(viewModel: models[index], onOpenForums: {}, onSelectDiscussion: { _ in })
                    }
                }
                .padding(Spacing.l)
            }
        }
    }

    private func assertOverview(_ name: String, _ viewModel: ForumOverviewViewModel) {
        assertSnapshotMatrix(name) {
            NavigationStack { ForumOverviewView(viewModel: viewModel, onSelect: { _ in }) }
        }
    }

    /// The tile that leads to the overview, above the course list.
    func testCoursesWithForum() {
        assertSnapshotMatrix("courses_forum_tile") {
            CoursesView(
                state: .loaded(SnapshotFixtures.courses),
                searchText: .constant(""),
                semesters: [SnapshotFixtures.semester],
                selectedSemesterId: SnapshotFixtures.semester.id,
                onSelect: { _ in },
                onOpenForums: {},
                onSelectSemester: { _ in },
                onRetry: {}
            )
        }
    }

    private static let discussions = [
        discussion("Regeln für dieses *Forum*", sticky: true, closed: true, author: "Prof. Dr. Ada Beispiel"),
        discussion("Frage zu Blatt 3", type: "Fragen", author: "Maxi Muster", postings: 12, unread: 3, hours: 2),
        discussion("Wer kommt mit in die Lerngruppe?", postings: 1, hours: 30)
    ]

    private static func discussion(
        _ title: String,
        courseId: String = "c1",
        sticky: Bool = false,
        closed: Bool = false,
        type: String? = nil,
        author: String? = nil,
        postings: Int = 1,
        unread: Int = 0,
        hours: Double = 70
    ) -> ForumDiscussion {
        let date = SnapshotFixtures.pinnedNow.addingTimeInterval(-hours * 3_600)
        return ForumDiscussion(
            id: title, orgId: SnapshotFixtures.orgId, courseId: courseId, topicId: nil, title: title, isSticky: sticky,
            isClosed: closed, author: author.map { ForumAuthor(id: $0, name: $0) },
            discussionType: type.map { ForumDiscussionType(id: $0, name: $0) }, postingsCount: postings,
            unreadPostingsCount: unread, recentActivity: date, mkdate: date, chdate: date
        )
    }
}
