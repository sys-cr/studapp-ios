//
// NextEventLargeView.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// `.systemLarge` view for the NextEventWidget.
// Header carries the next event prominently (course title, day-of-
// week + time range, optional location); the body lists up to four
// follow-up events in a compact two-column table (time · course).
//
//
// Privacy:
//   - Only course name + time + room – same constraints as Small /
//     Medium. No lecturer names, no descriptions.
//

import StudIpUI
import SwiftUI
import WidgetKit

/// `.systemLarge` (329x345 pt equivalent) – next event prominent
/// header + 4-row follow-up plan.
struct NextEventLargeView: View {
    let entry: NextEventEntry

    var body: some View {
        if self.entry.isStale {
            self.staleView
        } else if self.entry.upcomingEvents.isEmpty {
            self.emptyView
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if let next = entry.nextEvent {
                    self.headerCard(next)
                }
                if self.entry.upcomingEvents.count > 1 {
                    Divider().opacity(0.5)
                    self.followupPlan
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Header (next event)

    private func headerCard(_ event: WidgetEventSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("widget.next_event.large.header")
                .font(.caption2.weight(.semibold))
                .widgetSecondaryText()
                .textCase(.uppercase)
            HStack(spacing: 6) {
                Circle()
                    .fill(WidgetPrivacy.colorDot(for: event.colorGroup))
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text(verbatim: event.courseTitle)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .lineLimit(2)
                    .privacySensitive()
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Text(verbatim: self.dayLabel(event.startDate))
                    .font(.subheadline.weight(.medium))
                    .widgetSecondaryText()
                Text(verbatim: "·")
                    .foregroundStyle(.tertiary)
                Text(verbatim: self.timeRange(event))
                    .font(.subheadline.weight(.semibold))
            }
            if let location = event.location, location.isEmpty == false {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .widgetSecondaryText()
                    .lineLimit(1)
                    .privacySensitive()
            }
        }
    }

    // MARK: - Follow-up plan

    /// Up to 4 follow-up events in `time · course`-rows.
    private var followupPlan: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("widget.next_event.large.plan")
                .font(.caption2.weight(.semibold))
                .widgetSecondaryText()
                .textCase(.uppercase)
            ForEach(self.entry.upcomingEvents.dropFirst().prefix(4).indices, id: \.self) { index in
                let event = self.entry.upcomingEvents[index + 1]
                HStack(spacing: 8) {
                    Text(verbatim: self.dayTimeLabel(event.startDate))
                        .font(.system(.caption, design: .rounded).monospacedDigit())
                        .widgetSecondaryText()
                        .frame(width: 80, alignment: .leading)
                    Circle()
                        .fill(WidgetPrivacy.colorDot(for: event.colorGroup))
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(verbatim: event.courseTitle)
                        .font(.caption)
                        .lineLimit(1)
                        .privacySensitive()
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - States

    private var staleView: some View {
        VStack(alignment: .center, spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.title2)
                .widgetSecondaryText()
            Text("widget.next_event.stale")
                .font(.subheadline.weight(.medium))
            Text("widget.next_event.stale.detail")
                .font(.caption)
                .widgetSecondaryText()
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("widget.next_event.stale.a11y"))
    }

    private var emptyView: some View {
        VStack(alignment: .center, spacing: 8) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.title2)
                .foregroundStyle(StudAppColor.success)
            Text("widget.next_event.empty")
                .font(.subheadline.weight(.medium))
            Text("widget.next_event.empty.detail")
                .font(.caption)
                .widgetSecondaryText()
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("widget.next_event.empty.a11y"))
    }

    // MARK: - Formatters

    private func timeRange(_ event: WidgetEventSnapshot) -> String {
        StudAppTimeFormat.clockRange(from: event.startDate, to: event.endDate)
    }

    /// "Heute" / "Morgen" / weekday – same heuristic as the home cover.
    private func dayLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return String(localized: "widget.next_event.day.today")
        }
        if calendar.isDateInTomorrow(date) {
            return String(localized: "widget.next_event.day.tomorrow")
        }
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEdM")
        return formatter.string(from: date)
    }

    /// Compact "Mo 27 · 10:15" – packs date hint + start time into a
    /// fixed-width cell so the follow-up rows align cleanly.
    private func dayTimeLabel(_ date: Date) -> String {
        let dayFormatter = DateFormatter()
        dayFormatter.setLocalizedDateFormatFromTemplate("EEEd")
        return "\(dayFormatter.string(from: date)) · \(StudAppTimeFormat.clock(date))"
    }
}
