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
import StudIpPlatform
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

    /// The current course with its own picture, and below it one without.
    func testCurrentCourseTile() async throws {
        let host = "studip.example.org"
        let picture = try XCTUnwrap(URL(string: "https://\(host)/pictures/course/c1_medium.png"))
        let loader = Self.solidPictureLoader(serving: picture)
        // The tile's 44 points at the scale of the rendered device.
        _ = try await loader.image(at: picture, maxPixel: 132, allowedHost: host)
        let source = CoursePictureSource(loader: loader, allowedHost: host)
        var withPicture = SnapshotFixtures.courses[0]
        withPicture.avatarURL = picture

        assertSnapshotMatrix("home_current_course") {
            VStack(spacing: Spacing.l) {
                CurrentCourseWidget(course: withPicture, pictures: source, onTap: {})
                CurrentCourseWidget(course: SnapshotFixtures.courses[1], pictures: source, onTap: {})
                Spacer()
            }
            .padding(Spacing.l)
        }
    }

    /// Serves one plain tone for `picture` and nothing for any other address.
    private static func solidPictureLoader(serving picture: URL) -> RemoteImageLoader {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).pngData { context in
            UIColor(red: 0.18, green: 0.49, blue: 0.42, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        return RemoteImageLoader { url in
            let response = HTTPURLResponse(
                url: url, statusCode: url == picture ? 200 : 404, httpVersion: nil,
                headerFields: ["Content-Type": "image/png"]
            )
            return (png, response ?? URLResponse())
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

    /// A course picture stands in for the monogram. The loader serves a plain
    /// tone and has it in memory before the render, so nothing is fetched;
    /// the second picture cannot be loaded and leaves the monogram.
    func testCoursesWithPictures() async throws {
        let host = "studip.example.org"
        let picture = try XCTUnwrap(URL(string: "https://\(host)/pictures/course/c1_medium.png"))
        let broken = try XCTUnwrap(URL(string: "https://\(host)/pictures/course/c2_medium.png"))
        let loader = Self.solidPictureLoader(serving: picture)
        // The list row's 40 points at the scale of the rendered device.
        _ = try await loader.image(at: picture, maxPixel: 120, allowedHost: host)
        var courses = SnapshotFixtures.courses
        courses[0].avatarURL = picture
        courses[1].avatarURL = broken

        assertSnapshotMatrix("courses_pictures") {
            CoursesView(
                state: .loaded(courses),
                searchText: .constant(""),
                semesters: [SnapshotFixtures.semester],
                selectedSemesterId: SnapshotFixtures.semester.id,
                onSelect: { _ in },
                pictures: CoursePictureSource(loader: loader, allowedHost: host),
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

    func testOverlappingTimetable() {
        assertSnapshotMatrix("overlapping_timetable") {
            ScheduleWeekView(model: SnapshotFixtures.overlappingWeek)
        }
    }
}
