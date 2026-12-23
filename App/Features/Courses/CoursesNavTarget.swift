//
//  CoursesNavTarget.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Push destinations on the courses NavigationStack.
//
//  Lives as a standalone type instead of a private enum inside the root
//  view because other tabs (e.g. schedule) need to write values into
//  the courses stack when the user jumps from an event to the matching
//  course – cross-tab navigation, see ``MainTabView`` in `RootView.swift`.
//

import Foundation
import StudIpCore

/// Push destinations on the courses NavigationStack.
///
/// `Hashable` for `NavigationStack(path:)`. Extensible – e.g. a future
/// `case roster(courseId)` for the participants list of a course.
enum CoursesNavTarget: Hashable {
    /// Course detail. Pushed when the user taps a course in the course
    /// list **or** taps the title of a course in the EventDetailView in
    /// the schedule tab (cross-tab jump, afterwards landing on the
    /// course detail view in the courses tab).
    case detail(courseId: String)

    /// Course root folder list – the user tapped the files widget in
    /// the course detail. Pushes a ``FolderTreeView`` with the
    /// top-level folders of that course.
    case courseRoot(courseId: String, courseTitle: String)

    /// Full course description – the user tapped the description card
    /// in the course detail. Pushes a dedicated
    /// ``CourseDescriptionView`` with the untruncated text. Descriptions
    /// can be very long – the card in the detail only shows the first
    /// few lines.
    case courseDescription(courseTitle: String, descriptionPlain: String)

    /// Subfolder drill-down from the course-detail files widget or
    /// from a deeper folder level.
    case subfolder(folderId: String, folderName: String)

    /// Event detail from a course-detail events widget. `Event` is
    /// `Hashable` (see `Event.swift`) and thus fits as a navigation-path
    /// value.
    case eventDetail(Event)

    /// Full Ablaufplan of a course – the user tapped the schedule-plan
    /// widget in the course detail. Pushes a ``CourseSchedulePlanView``
    /// with every event of that course (past + future), grouped by day.
    /// The course title travels with the target so the destination can
    /// set its NavigationTitle without re-querying the repository.
    case courseSchedulePlan(courseId: String, courseTitle: String)

    /// Read-only catalogue detail. Pushed when the user taps a row
    /// in the catalogue search or browse list. Differs from
    /// `.detail` in two ways: the user is **not** enrolled, so the
    /// view shows the public attributes only and surfaces a
    /// prominent "Open in Stud.IP" button instead of in-app
    /// actions. The regular `.detail` push remains the path for
    /// enrolled courses from "My courses".
    case catalogueDetail(courseId: String)

    /// Native course forum (new since Stud.IP 6.1) – the user tapped the
    /// forum tool tile in the course detail. Pushes the course's discussions
    /// as one flat list. `webForumURL` is the course's web forum, carried so
    /// the page can offer it when the API denies the read route.
    case courseForum(courseId: String, courseTitle: String, webForumURL: URL?)

    /// The forums of all current courses – the user tapped the forum tile
    /// above the course list.
    case forumOverview

    /// One forum discussion – the user tapped a thread in the forum list.
    /// Pushes the postings timeline with the reply composer. `webForumURL`
    /// travels on for the same fallback.
    case courseForumDiscussion(discussion: ForumDiscussion, webForumURL: URL?)
}
