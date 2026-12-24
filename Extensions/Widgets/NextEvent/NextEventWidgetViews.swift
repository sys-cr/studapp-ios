//
// NextEventWidgetViews.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// SwiftUI views for small + medium variants of
// NextEventWidget.
//
// Privacy:
// - Only course name + time + room; course and room are marked
//   `.privacySensitive()`, so iOS redacts them while the device is locked
// - No instructor names, no file contents
// - Empty-state + stale-state communicate friendlily
//
// A11y:
// - `accessibilityElement(children:.combine)` on cards
// - VoiceOver reads the next event as a single coherent phrase
//

import StudIpUI
import SwiftUI
import WidgetKit

/// Small (155x155 pt equivalent) – shows only the next event.
struct NextEventSmallView: View {
    let entry: NextEventEntry

    var body: some View {
        if self.entry.isStale {
            self.staleView
        } else if let next = entry.nextEvent {
            VStack(alignment: .leading, spacing: 6) {
                self.courseLabel(next)
                Spacer(minLength: 0)
                if let day = self.entry.dayLabelUnlessToday(next.startDate) {
                    Text(verbatim: day)
                        .font(.caption.weight(.medium))
                        .widgetSecondaryText()
                        .lineLimit(1)
                }
                Text(verbatim: self.timeRange(for: next))
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                if let location = next.location, location.isEmpty == false {
                    Label(location, systemImage: "mappin")
                        .font(.caption2)
                        .widgetSecondaryText()
                        .lineLimit(1)
                        .privacySensitive()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(self.a11yLabel(for: next)))
        } else {
            self.emptyView
        }
    }

    private var staleView: some View {
        VStack(spacing: 6) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.title3)
                .widgetSecondaryText()
            Text("widget.next_event.stale")
                .font(.caption2)
                .multilineTextAlignment(.center)
                .widgetSecondaryText()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("widget.next_event.stale.a11y"))
    }

    private var emptyView: some View {
        VStack(spacing: 6) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.title3)
                .foregroundStyle(StudAppColor.success)
            Text("widget.next_event.empty")
                .font(.caption2)
                .multilineTextAlignment(.center)
                .widgetSecondaryText()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("widget.next_event.empty.a11y"))
    }

    private func courseLabel(_ event: WidgetEventSnapshot) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(WidgetPrivacy.colorDot(for: event.colorGroup))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(verbatim: event.courseTitle)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .lineLimit(2)
                .privacySensitive()
        }
    }

    private func timeRange(for event: WidgetEventSnapshot) -> String {
        StudAppTimeFormat.clockRange(from: event.startDate, to: event.endDate)
    }

    private func a11yLabel(for event: WidgetEventSnapshot) -> String {
        let start = StudAppTimeFormat.clock(event.startDate)
        let label = if let location = event.location, location.isEmpty == false {
            String(localized: "widget.next_event.a11y.next_at_location \(event.courseTitle) \(start) \(location)")
        } else {
            String(localized: "widget.next_event.a11y.next \(event.courseTitle) \(start)")
        }
        return [label, self.entry.dayLabelUnlessToday(event.startDate)].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Medium (329x155 pt equivalent) – shows the next event prominently
/// plus a list of the next 2–3 events.
struct NextEventMediumView: View {
    let entry: NextEventEntry

    var body: some View {
        if self.entry.isStale {
            self.staleView
        } else if self.entry.upcomingEvents.isEmpty {
            self.emptyView
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if let next = entry.nextEvent {
                    self.nextEventHeader(next)
                }
                if self.entry.upcomingEvents.count > 1 {
                    Divider().opacity(0.5)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(self.entry.followUpEvents(limit: 2).enumerated()), id: \.offset) { _, event in
                            self.laterEventRow(event)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
        }
    }

    private func nextEventHeader(_ event: WidgetEventSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(WidgetPrivacy.colorDot(for: event.colorGroup))
                    .frame(width: 8, height: 8)
                Text(verbatim: event.courseTitle)
                    .font(.system(.headline, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .privacySensitive()
                Spacer()
            }
            HStack(spacing: 8) {
                Text(verbatim: self.entry.withDay(StudAppTimeFormat.clock(event.startDate), of: event.startDate))
                    .font(.system(.subheadline, design: .rounded).weight(.medium))
                    .lineLimit(1)
                if let location = event.location, location.isEmpty == false {
                    Text(verbatim: "·")
                        .foregroundStyle(.tertiary)
                    Label(location, systemImage: "mappin")
                        .font(.caption)
                        .labelStyle(.titleOnly)
                        .widgetSecondaryText()
                        .lineLimit(1)
                        .privacySensitive()
                }
            }
        }
    }

    private func laterEventRow(_ event: WidgetEventSnapshot) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: self.entry.withDay(StudAppTimeFormat.clock(event.startDate), of: event.startDate))
                .font(.system(.caption, design: .rounded).monospacedDigit())
                .widgetSecondaryText()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 104, alignment: .leading)
            Circle()
                .fill(WidgetPrivacy.colorDot(for: event.colorGroup))
                .frame(width: 6, height: 6)
            Text(verbatim: event.courseTitle)
                .font(.caption)
                .lineLimit(1)
                .privacySensitive()
            Spacer()
        }
    }

    private var staleView: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.title2)
                .widgetSecondaryText()
            VStack(alignment: .leading, spacing: 4) {
                Text("widget.next_event.stale")
                    .font(.subheadline.weight(.medium))
                Text("widget.next_event.stale.detail")
                    .font(.caption)
                    .widgetSecondaryText()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("widget.next_event.stale.a11y"))
    }

    private var emptyView: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.title2)
                .foregroundStyle(StudAppColor.success)
            VStack(alignment: .leading, spacing: 4) {
                Text("widget.next_event.empty")
                    .font(.subheadline.weight(.medium))
                Text("widget.next_event.empty.detail")
                    .font(.caption)
                    .widgetSecondaryText()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("widget.next_event.empty.a11y"))
    }
}
