//
//  SemesterSelector.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure helper that decides which semester to default-select for
//  picker UIs (course catalogue, files list, schedule). Lives in
//  StudIpCore so the rule is testable without involving the iOS
//  view-model machinery.
//

import Foundation

/// Picker default-selection for `Semester` lists.
public enum SemesterSelector {
    /// Default selection rule for browsing pickers (Catalogue, Files).
    ///
    /// Priority order:
    ///   1. The earliest **upcoming** visible semester (best UX for
    ///      students browsing the catalogue ahead of enrolment).
    ///   2. The server-flagged current semester (`isCurrent == true`).
    ///   3. The latest known visible semester (fallback for empty or
    ///      misconfigured semester lists).
    /// - Returns: `nil` when the visible-semester subset is empty.
    public static func defaultSemester(
        in semesters: [Semester],
        now: Date
    ) -> Semester? {
        let visible = semesters.filter(\.visible)
        if let upcoming = visible
            .filter({ $0.start > now })
            .min(by: { $0.start < $1.start }) {
            return upcoming
        }
        if let current = visible.first(where: { $0.isCurrent }) {
            return current
        }
        return visible.sorted(by: Semester.chronological).last
    }

    /// Default selection for the timetable: the semester running now.
    ///
    /// Priority order:
    ///   1. The server-flagged current semester (`isCurrent == true`).
    ///   2. The visible semester whose bounds contain `now`.
    ///   3. The latest known visible semester.
    /// - Returns: `nil` when the visible-semester subset is empty.
    public static func currentSemester(
        in semesters: [Semester],
        now: Date
    ) -> Semester? {
        let visible = semesters.filter(\.visible)
        if let current = visible.first(where: { $0.isCurrent }) {
            return current
        }
        if let running = visible.first(where: { $0.start <= now && now <= $0.end }) {
            return running
        }
        return visible.sorted(by: Semester.chronological).last
    }
}
