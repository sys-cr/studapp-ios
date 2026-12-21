//
//  StudAppRelativeTimestamp.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  SwiftUI wrapper around the relative-time buckets (see
//  ``RelativeTimeFormatter`` in StudIpCore).
//
//  Auto-update: ``TimelineView(.periodic(every: 60))`` re-buckets once
//  per minute. That matches the bucket granularity (the smallest step
//  is 15 min). No push, no Combine, no timer boilerplate.
//
//  For the "≥ 7 days" buckets we use the system `Date.FormatStyle` –
//  locale + region format follow the user setting automatically.
//

import StudIpCore
import SwiftUI

/// A fixed point in time to bucket against, instead of the clock.
///
/// Unset in the app, where the timeline drives the update once a minute.
/// Reference renders set it so the text does not depend on when the run
/// happened; otherwise "2 hours ago" turns into "3 days ago" overnight and
/// every image with a timestamp in it goes stale on its own.
private struct StudAppPinnedNowKey: EnvironmentKey {
    static let defaultValue: Date? = nil
}

public extension EnvironmentValues {
    /// Pins the "now" used by ``StudAppRelativeTimestamp``. `nil` uses the clock.
    var studAppPinnedNow: Date? {
        get { self[StudAppPinnedNowKey.self] }
        set { self[StudAppPinnedNowKey.self] = newValue }
    }
}

/// Shows a timestamp in the relative-time buckets:
///
/// - `< 1 min`   → "just now [action]"
/// - `1..59 min` → "X min ago" ({15, 30, 45})
/// - `1..23 h`   → "X h ago"
/// - `24..47 h`  → "yesterday, HH:mm"
/// - `2..6 days` → "X days ago"
/// - `≥ 7 days`  → absolute date + time
///
/// The view ticks once per minute, auto-updating.
public struct StudAppRelativeTimestamp: View {
    private let date: Date
    private let action: RelativeTimeAction

    @Environment(\.studAppPinnedNow) private var pinnedNow

    /// - Parameters:
    ///   - date: Point in time to display.
    ///   - action: Verb for the `< 1 min` bucket – e.g. `.uploaded`
    ///     for a successful file upload, `.opened` for recent files,
    ///     `.received` for an inbox message.
    public init(date: Date, action: RelativeTimeAction) {
        self.date = date
        self.action = action
    }

    /// The relative time text, refreshed every minute.
    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let bucket = RelativeTimeFormatter.bucketize(
                date: self.date,
                now: self.pinnedNow ?? context.date,
                action: self.action
            )
            self.label(for: bucket)
        }
    }

    @ViewBuilder
    private func label(for bucket: RelativeTimeBucket) -> some View {
        switch bucket {
        case let .justNow(action):
            Text(self.justNowKey(for: action))

        case let .minutesAgo(m):
            Text("common.time.minutes_ago \(m)")

        case let .hoursAgo(h):
            Text("common.time.hours_ago \(h)")

        case let .yesterdayAt(h, m):
            // "yesterday, 14:23" – time as "HH:mm" (locale-neutral
            // 24-h form; Stud.IP display convention).
            let time = String(format: "%02d:%02d", h, m)
            Text("common.time.yesterday_at \(time)")

        case let .daysAgo(d):
            Text("common.time.days_ago \(d)")

        case let .absoluteDateTime(date):
            // Locale-aware via system `Date.FormatStyle` – the user
            // region decides between "04.05.2026, 14:23" and
            // "05/04/2026, 2:23 PM".
            Text(
                date,
                format: Date.FormatStyle()
                    .day().month().year()
                    .hour().minute()
            )
        }
    }

    private func justNowKey(for action: RelativeTimeAction) -> LocalizedStringKey {
        switch action {
        case .sent: "common.time.just_now.sent"
        case .uploaded: "common.time.just_now.uploaded"
        case .downloaded: "common.time.just_now.downloaded"
        case .opened: "common.time.just_now.opened"
        case .received: "common.time.just_now.received"
        }
    }
}

// MARK: - Previews

#Preview("Just-now / sent") {
    StudAppRelativeTimestamp(
        date: Date().addingTimeInterval(-10),
        action: .sent
    )
    .padding()
}

#Preview("Minutes ago (30)") {
    StudAppRelativeTimestamp(
        date: Date().addingTimeInterval(-25 * 60),
        action: .opened
    )
    .padding()
}

#Preview("Hours ago (3)") {
    StudAppRelativeTimestamp(
        date: Date().addingTimeInterval(-3 * 3_600),
        action: .uploaded
    )
    .padding()
}

#Preview("Yesterday at 09:15") {
    StudAppRelativeTimestamp(
        date: Date().addingTimeInterval(-30 * 3_600),
        action: .received
    )
    .padding()
}

#Preview("Days ago (4)") {
    StudAppRelativeTimestamp(
        date: Date().addingTimeInterval(-4 * 86_400),
        action: .opened
    )
    .padding()
}

#Preview("Absolute (3 weeks)") {
    StudAppRelativeTimestamp(
        date: Date().addingTimeInterval(-21 * 86_400),
        action: .uploaded
    )
    .padding()
}
