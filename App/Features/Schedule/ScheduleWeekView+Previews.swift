//
//  ScheduleWeekView+Previews.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  SwiftUI `#Preview` definitions for ``ScheduleWeekView``. Split out
//  of the main file so the file-size budget stays green
//  without trimming previews.
//

#if DEBUG

    import SwiftUI

    #Preview("ScheduleWeek – Empty") {
        ScheduleWeekView(model: ScheduleWeekPreviewData.empty)
    }

    #Preview("ScheduleWeek – Loading") {
        ScheduleWeekView(model: ScheduleWeekPreviewData.loading)
    }

    #Preview("ScheduleWeek – Loaded") {
        ScheduleWeekView(model: ScheduleWeekPreviewData.loadedWeek())
    }

    #Preview("ScheduleWeek – Today's weekday") {
        ScheduleWeekView(model: ScheduleWeekPreviewData.loadedWithToday())
    }

    #Preview("ScheduleWeek – Dark") {
        ScheduleWeekView(model: ScheduleWeekPreviewData.loadedWeek())
            .preferredColorScheme(.dark)
    }

    #Preview("ScheduleWeek – Dynamic Type XXL") {
        ScheduleWeekView(model: ScheduleWeekPreviewData.loadedWeek())
            .environment(\.dynamicTypeSize, .accessibility3)
    }

    #Preview("ScheduleWeek – Error") {
        ScheduleWeekView(
            model: ScheduleWeekPreviewData.error(messageKey: "feat.schedule.week.error.body")
        )
    }

#endif
