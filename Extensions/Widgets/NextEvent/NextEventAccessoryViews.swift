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
//   - `.accessoryCircular` – small icon + minutes-to-start
//   - `.accessoryRectangular` – three-line course / time / location
//
// Privacy: same constraints as Small / Medium – only course title,
// time, location. No lecturer names, no descriptions. The Lock Screen
// is readable without unlocking, so course and room are marked
// `.privacySensitive()`: iOS redacts them while the device is locked.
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
        if let next = entry.nextEvent {
            Text(verbatim: "\(next.courseTitle) · \(StudAppTimeFormat.clock(next.startDate))")
                .accessibilityLabel(Text(self.a11yLabel(next)))
                .privacySensitive()
        } else if self.entry.isStale {
            Text("widget.next_event.stale")
        } else {
            Text("widget.next_event.inline.empty")
        }
    }

    private func a11yLabel(_ event: WidgetEventSnapshot) -> String {
        "\(event.courseTitle), \(StudAppTimeFormat.clock(event.startDate))"
    }
}

// MARK: - Circular

/// Circular complication for the lock-screen. Shows the minutes
/// until the next event in the center, with a calendar glyph
/// behind it.
struct NextEventAccessoryCircularView: View {
    let entry: NextEventEntry

    var body: some View {
        if let next = entry.nextEvent {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "calendar")
                        .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                        .foregroundStyle(.secondary)
                    Text(verbatim: self.minutesUntil(next.startDate))
                        .font(.system(.callout, design: .rounded).weight(.bold))
                        .monospacedDigit()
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

    /// "12m" / "1h" / "23h" depending on the distance. Returns "now"
    /// when the event has already started but not yet ended.
    private func minutesUntil(_ date: Date) -> String {
        let interval = date.timeIntervalSinceNow
        if interval <= 0 {
            return String(localized: "widget.next_event.now")
        }
        let minutes = Int(interval / 60)
        if minutes < 60 {
            return "\(minutes)m"
        }
        let hours = minutes / 60
        return "\(hours)h"
    }

    private func a11yLabel(_ event: WidgetEventSnapshot) -> String {
        let interval = event.startDate.timeIntervalSinceNow
        if interval <= 0 {
            return String(localized: "widget.next_event.a11y.starts_now \(event.courseTitle)")
        }
        let minutes = Int(interval / 60)
        return String(
            localized: "widget.next_event.a11y.in_minutes \(event.courseTitle) \(minutes)"
        )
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
        if let next = entry.nextEvent {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: next.courseTitle)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(1)
                    .privacySensitive()
                Text(verbatim: self.timeRange(next))
                    .font(.system(.caption, design: .rounded).weight(.medium))
                    .monospacedDigit()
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
        } else if self.entry.isStale {
            Label("widget.next_event.stale", systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline)
                .accessibilityLabel(Text("widget.next_event.stale.a11y"))
        } else {
            Label("widget.next_event.empty", systemImage: "calendar.badge.checkmark")
                .font(.subheadline)
                .accessibilityLabel(Text("widget.next_event.empty.a11y"))
        }
    }

    private func timeRange(_ event: WidgetEventSnapshot) -> String {
        StudAppTimeFormat.clockRange(from: event.startDate, to: event.endDate)
    }

    private func a11yLabel(_ event: WidgetEventSnapshot) -> String {
        let location = event.location.map { ", \($0)" } ?? ""
        return "\(event.courseTitle), \(self.timeRange(event))\(location)"
    }
}
