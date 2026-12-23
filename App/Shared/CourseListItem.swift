//
//  CourseListItem.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  UI view model of the course list.
//
//  Deliberately NOT in `StudIpCore`: the domain `Course` model lives
//  there (`StudIpCore/Domain/Course.swift`) and carries tenant /
//  semester foreign keys, membership color, and university context.
//  This file is the list representation for the course list – it is
//  assembled by ``CoursesViewModel`` from the domain model + the
//  semester cache so the view layer only has to know one data type.
//

import Foundation

/// View model of a course for the course list.
///
/// Tenant isolation: this structure contains no cross-university
/// identifiers – it is filled exclusively in the context of the
/// currently active `Organization` from the domain model. The tenant
/// key stays in the repository layer.
struct CourseListItem: Identifiable, Hashable {
    /// Stable JSON:API resource ID (UUID string) – 1:1 from
    /// `StudIpCore/Course/id`.
    let id: String

    /// Visible course name.
    let title: String

    /// Short label of the teaching person(s), comma-separated.
    /// Currently empty (the lecturer list arrives with the course
    /// detail view once we also sync `course-memberships` names).
    let lecturers: String

    /// Label of the semester for the list sub-line, e.g.
    /// "Sommersemester 2026" or "SoSe26".
    /// Filled from `StudIpCore/Semester/title` (`token` as fallback).
    let semesterLabel: String

    /// Number of unread announcements.
    /// Currently always 0 – the read marking lives in its own
    /// read-receipts table. The UI hides the badge when 0.
    let unreadAnnouncementCount: Int

    /// 1- to 2-letter monogram for the course avatar.
    /// Passed through from `StudIpCore/Course/monogram`.
    let monogram: String

    /// Stud.IP colour group (`seminar_user.gruppe`, 0–8). `nil` while it
    /// is not known → UI uses the deterministic course-ID hash fallback
    /// from `StudAppColor/color(forCourseID:)`.
    let colorGroup: Int?

    /// Whether the course is a Stud.IP study group; the course list
    /// shows study groups in their own section.
    var isStudyGroup: Bool = false

    /// The picture the course set in Stud.IP; `nil` shows the monogram.
    var avatarURL: URL?

    /// The institution's course number, e.g. "INF26.042"; the search finds
    /// it, the row does not show it.
    var number: String?
}
