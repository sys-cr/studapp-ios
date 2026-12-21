//
//  TabRootSnapshotTests.swift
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

/// Reference renders of the five tab roots, populated rather than empty:
/// an empty screen hides exactly the layout faults these images exist to
/// catch. The content views take plain state, so no dependency container is
/// needed - the navigation wrappers around them are not what breaks.
@MainActor
final class TabRootSnapshotTests: XCTestCase {
    func testHome() {
        assertSnapshotMatrix("home") {
            HomeCoverView(
                viewModel: HomeCoverViewModel(initialState: SnapshotFixtures.homeState),
                avatarInitials: "BS",
                onSelectTab: { _ in }
            )
        }
    }

    func testCourses() {
        assertSnapshotMatrix("courses") {
            CoursesView(
                state: .loaded(SnapshotFixtures.courses),
                searchText: .constant(""),
                semesters: [SnapshotFixtures.semester],
                selectedSemesterId: SnapshotFixtures.semester.id,
                onSelect: { _ in },
                onSelectSemester: { _ in },
                onRetry: {}
            )
        }
    }

    func testEvents() {
        assertSnapshotMatrix("events") {
            EventsView(
                state: .loaded(SnapshotFixtures.events),
                onSelect: { _ in },
                onRetry: {}
            )
        }
    }

    func testFiles() {
        assertSnapshotMatrix("files") {
            AllFilesByCourseView(
                viewModel: AllFilesByCourseViewModel(
                    loadedFiles: SnapshotFixtures.files,
                    availableSemesters: [SnapshotFixtures.semester],
                    selectedSemesterId: SnapshotFixtures.semester.id,
                    currentUserDisplayName: "Bodo Steffen"
                ),
                onSelectFile: { _ in },
                onSelectCourse: { _, _ in },
                onSelectPersonal: { _, _ in }
            )
        }
    }

    func testMessages() {
        assertSnapshotMatrix("messages") {
            MessagesView(
                state: .loaded(SnapshotFixtures.messages),
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                currentUserId: "me"
            )
        }
    }

    /// The bar below a file preview: the save action, then its confirmation.
    func testFileSaveBar() {
        assertSnapshotMatrix("file_save_bar") {
            VStack(spacing: Spacing.l) {
                Spacer()
                FileSaveBar(isSaved: false, onSave: {})
                FileSaveBar(isSaved: true, onSave: {})
            }
            .background(StudAppColor.background)
        }
    }

    /// Marking a large selection as read counts the finished requests.
    func testMessagesBulkProgress() {
        assertSnapshotMatrix("messages_bulk_progress") {
            ZStack {
                MessagesView(
                    state: .loaded(SnapshotFixtures.messages),
                    searchText: .constant(""),
                    onSelect: { _ in },
                    onRetry: {},
                    currentUserId: "me"
                )
                MessagesBulkProgressOverlay(progress: .init(completed: 13, total: 37))
            }
        }
    }

    /// The week template. Android covers the same surface, so a divergence
    /// between the two shows up as a picture.
    func testEventsTimetable() {
        assertSnapshotMatrix("events_timetable") {
            ScheduleWeekView(model: SnapshotFixtures.scheduleWeek)
        }
    }
}
