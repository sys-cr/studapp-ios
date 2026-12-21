//
//  CourseDetailEventWidgetRow.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Compact events row for the events widget inside ``CourseDetailView``.
//  Layout analogous to ``TodayWidget`` on the home cover – date/time
//  column on the left (fixed format, monospaced digits), title and
//  location on the right. The schedule-plan block around it is the button.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Compact events row for the events widget inside ``CourseDetailView``.
///
/// Layout analogous to ``TodayWidget`` on the home cover – date/time
/// column on the left (fixed format, monospaced digits), title and
/// location on the right. The schedule-plan block around it is the button.
struct CourseDetailEventWidgetRow: View {
    let event: Event

    /// Stud.IP colour group of the course, for the stripe beside the title.
    var colorGroup: Int?

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Self.dayFormatter.string(from: self.event.start))
                    .font(StudAppFont.footnote.weight(.semibold))
                    .foregroundStyle(StudAppColor.textSecondary)
                    .monospacedDigit()
                Text(verbatim: StudAppTimeFormat.clock(self.event.start))
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
            }
            RoundedRectangle(cornerRadius: 2)
                .fill(StudAppColor.courseGroupColor(self.colorGroup))
                .frame(width: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                StudAppHyphenatedText(EventTitleCleaner.clean(self.event.title), size: 15, relativeTo: .subheadline)
                    .foregroundStyle(.primary)
                if self.event.isCancelled {
                    CancelledSessionMark()
                }
                if let location = event.location, location.isEmpty == false {
                    Text(verbatim: location)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: HitTarget.minimum)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.a11yLabel))
    }

    private var a11yLabel: String {
        let parts: [String] = [
            self.event.isCancelled ? CancelledSessionMark.spokenPrefix : "",
            Self.dateTimeFormatter.string(from: self.event.start),
            EventTitleCleaner.clean(self.event.title),
            self.event.location ?? ""
        ].filter { $0.isEmpty == false }
        return parts.joined(separator: ", ")
    }

    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.setLocalizedDateFormatFromTemplate("EEEdM")
        return df
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .full
        df.timeStyle = .short
        return df
    }()
}
