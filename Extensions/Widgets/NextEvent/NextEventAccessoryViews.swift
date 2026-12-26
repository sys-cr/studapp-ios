//
// NextEventAccessoryViews.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Lock-Screen / Accessory views for the
// NextEventWidget. Three families:
//   - `.accessoryInline` – single line below the clock
//   - `.accessoryCircular` – small icon + time to start
//   - `.accessoryRectangular` – three-line course / time / location
//
// Privacy: same constraints as Small / Medium – only course title,
// time, location. No lecturer names, no descriptions. The Lock Screen
// is readable without unlocking, so course and room are marked
// `.privacySensitive()`; whether and when iOS hides them is up to the system.
//

import StudIpUI
import SwiftUI
import WidgetKit

// MARK: - Inline

/// Single-line view below the lock-screen clock. Format:
/// `Vorlesung Informatik 1 · 10:15` (course title abbreviated by
/// iOS if needed).
struct NextEventAccessoryInlineView: View {
    let entry: NextEventEntry

    var body: some View {
        if self.entry.isStale {
            Text("widget.next_event.stale")
        } else if let next = entry.nextEvent {
            Text(verbatim: "\(next.courseTitle) · \(self.time(next))")
                .accessibilityLabel(Text(verbatim: "\(next.courseTitle), \(self.time(next))"))
                .privacySensitive()
        } else {
            Text("widget.next_event.inline.empty")
        }
    }

    private func time(_ event: WidgetEventSnapshot) -> String {
        self.entry.withDay(StudAppTimeFormat.clock(event.startDate), of: event.startDate)
    }
}

// MARK: - Circular

/// Circular complication for the lock-screen. Shows the time left
/// until the next event in the center, with a calendar glyph
/// above it.
struct NextEventAccessoryCircularView: View {
    let entry: NextEventEntry

    var body: some View {
        if self.entry.isStale {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "arrow.triangle.2.circlepath")
                    .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(Text("widget.next_event.stale.a11y"))
        } else if let next = entry.nextEvent {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "calendar")
                        .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                        .foregroundStyle(.secondary)
                    self.countdown(to: next.startDate)
                        .font(.system(.callout, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 4)
                }
            }
            .accessibilityLabel(Text(self.a11yLabel(next)))
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "calendar.badge.checkmark")
                    .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(Text("widget.next_event.empty.a11y"))
        }
    }

    /// A ticking countdown in the last hour, "5h" on the same day, the
    /// weekday beyond that, "now" while the event runs.
    @ViewBuilder
    private func countdown(to start: Date) -> some View {
        switch self.entry.countdown(to: start) {
        case .running:
            Text("widget.next_event.now")
        case let .minutes(start):
            Text(timerInterval: self.entry.date ... start, countsDown: true, showsHours: false)
        case let .hours(hours):
            Text(verbatim: "\(hours)h")
        case let .day(start):
            Text(start, format: .dateTime.weekday(.abbreviated))
        }
    }

    /// Names the start time rather than the distance, which would be out of
    /// date before the next timeline entry.
    private func a11yLabel(_ event: WidgetEventSnapshot) -> String {
        if self.entry.countdown(to: event.startDate) == .running {
            return String(localized: "widget.next_event.a11y.starts_now \(event.courseTitle)")
        }
        let start = StudAppTimeFormat.clock(event.startDate)
        return [
            String(localized: "widget.next_event.a11y.next \(event.courseTitle) \(start)"),
            self.entry.dayLabelUnlessToday(event.startDate)
        ].compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: - Rectangular

/// Rectangular lock-screen widget (≈ 3 text lines + 1 small status
/// line). Format:
///   Lecture Computer Science 1
///   10:15–11:45
///   [mappin] HS 1
struct NextEventAccessoryRectangularView: View {
    let entry: NextEventEntry

    var body: some View {
        if self.entry.isStale {
            Label("widget.next_event.stale", systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline)
                .accessibilityLabel(Text("widget.next_event.stale.a11y"))
        } else if let next = entry.nextEvent {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: next.courseTitle)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .privacySensitive()
                Text(verbatim: self.timeRange(next))
                    .font(.system(.caption, design: .rounded).weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let location = next.location, location.isEmpty == false {
                    Label(location, systemImage: "mappin")
                        .font(.caption2)
                        .lineLimit(1)
                        .privacySensitive()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(self.a11yLabel(next)))
            // The combined label repeats course and room.
            .privacySensitive()
        } else {
            Label("widget.next_event.empty", systemImage: "calendar.badge.checkmark")
                .font(.subheadline)
                .accessibilityLabel(Text("widget.next_event.empty.a11y"))
        }
    }

    private func timeRange(_ event: WidgetEventSnapshot) -> String {
        self.entry.withDay(
            StudAppTimeFormat.clockRange(from: event.startDate, to: event.endDate),
            of: event.startDate
        )
    }

    private func a11yLabel(_ event: WidgetEventSnapshot) -> String {
        let location = event.location.map { ", \($0)" } ?? ""
        return "\(event.courseTitle), \(self.timeRange(event))\(location)"
    }
}
