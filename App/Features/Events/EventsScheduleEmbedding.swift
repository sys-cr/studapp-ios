//
//  EventsScheduleEmbedding.swift
//  App / Features / Events
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Hooks through which the tab shell plugs the timetable and the calendar
//  subscription into the schedule tab, so this feature needs no knowledge
//  of their view models.
//

import SwiftUI

/// Timetable shown in the week mode of the schedule tab.
struct ScheduleWeekEmbedding {
    /// Reloads the timetable data.
    let refresh: () async -> Void
    /// Builds the timetable. Slot taps report the course id; the counters
    /// fire the PDF export and the print dialog.
    let makeScene: (
        _ onSelectCourse: @escaping (String) -> Void,
        _ savePDFTrigger: Int,
        _ printTrigger: Int
    ) -> AnyView
}

/// "Subscribe personal calendar" flow.
struct CalendarSubscribeEmbedding {
    /// Binds the flow to the org before the sheet opens.
    let bind: (_ orgId: String) async -> Void
    /// Builds the sheet content.
    let makeSheet: (_ onClose: @escaping () -> Void) -> AnyView
}
