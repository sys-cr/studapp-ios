//
//  CourseCardCatalogue.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which cards a course page can fill at all.
//
//  A card without its ground is not part of the arrangement: it appears
//  neither on the page nor in the sheet that arranges it, rather than
//  sitting there switched off. The ground is either the course itself (a
//  description, the person's role in it) or the institution (the features
//  it announces).
//
//  The chat asks the institution, not the card: the page is handed a chat
//  card either way, and that card renders nothing until it finds a
//  channel. Asking it whether the institution offers chat at all would
//  always answer yes.
//

import StudIpCore

enum CourseCardCatalogue {
    /// The cards this course can fill, in the app's own order.
    static func slots(
        hasDescription: Bool,
        hasAnnouncements: Bool,
        isLecturer: Bool,
        hasFiles: Bool,
        hasBlubber: Bool
    ) -> [CourseCardSlot] {
        var slots: [CourseCardSlot] = []
        if hasDescription { slots.append(.description) }
        slots.append(.schedulePlan)
        if hasAnnouncements { slots.append(.announcements) }
        slots.append(.lecturers)
        if isLecturer { slots.append(.participants) }
        if hasFiles { slots.append(.files) }
        if hasBlubber { slots.append(.blubber) }
        slots.append(.tools)
        return slots
    }
}
