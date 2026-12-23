//
//  TodayWidget.swift
//  App / Features / Home / Widgets
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Upcoming events on the overview in one block. The first one leads as
//  "next up" – when it starts, where it is – and the rest follow below a
//  divider with the course tone beside each title.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct TodayWidget: View {
    let events: [Event]
    /// Course ID → Stud.IP colour group.
    var colorGroups: [String: Int] = [:]
    /// Opens the schedule.
    let onTap: () -> Void
    /// Opens one session.
    var onSelectEvent: ((Event) -> Void)?

    @Environment(\.studAppPinnedNow) private var pinnedNow
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Width of the widest day-and-time column, so the colour bars and
    /// the titles of all rows start on the same line. Unused at
    /// accessibility sizes, where the time sits above the title.
    @State private var timeColumnWidth: CGFloat?

    var body: some View {
        WidgetCard(
            title: "feat.home.today.title",
            emphasized: self.events.isEmpty == false,
            onHeaderTap: self.onTap
        ) {
            let split = Event.splitNextSession(self.events)
            if let next = split.next {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    self.opening(next) {
                        StudAppNextUpEntry(
                            heading: "feat.home.next_up.title",
                            when: SessionTiming.whenText(for: next, now: self.pinnedNow ?? Date()),
                            title: EventTitleCleaner.clean(next.title),
                            time: StudAppTimeFormat.clockRange(from: next.start, to: next.end),
                            place: next.location,
                            colorGroup: self.colorGroup(of: next)
                        )
                    }
                    self.rows(split.others)
                }
            } else if self.events.isEmpty == false {
                self.rows(self.events)
            } else {
                Text("feat.home.today.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
    }

    private func colorGroup(of event: Event) -> Int? {
        event.courseId.flatMap { self.colorGroups[$0] }
    }

    // MARK: - Rows

    /// Wraps an entry in a button that opens that session.
    @ViewBuilder
    private func opening(_ event: Event, @ViewBuilder content: () -> some View) -> some View {
        if let onSelectEvent {
            Button { onSelectEvent(event) } label: {
                content().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            content()
        }
    }

    /// The sessions one below the other. Each row is a view of its own, so
    /// it is one tap target and one VoiceOver element; the shared width of
    /// the time column lines up the colour bars and the text.
    private func rows(_ events: [Event]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                if index > 0 {
                    Divider()
                }
                self.row(for: event)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onPreferenceChange(TimeColumnWidthKey.self) { self.timeColumnWidth = $0 }
    }

    private func row(for event: Event) -> some View {
        Group {
            if self.dynamicTypeSize.isAccessibilitySize {
                // Beside each other, time and title would both be squeezed
                // into narrow columns; the time goes on top instead.
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    self.time(for: event)
                    HStack(alignment: .top, spacing: Spacing.m) {
                        self.colourBar(for: event)
                        self.details(for: event)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: Spacing.m) {
                    self.time(for: event)
                        .fixedSize()
                        .background(GeometryReader { proxy in
                            Color.clear.preference(key: TimeColumnWidthKey.self, value: proxy.size.width)
                        })
                        .frame(width: self.timeColumnWidth, alignment: .leading)
                    self.colourBar(for: event)
                    self.details(for: event)
                }
            }
        }
        // Lets the colour bar take the height of the taller column.
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: HitTarget.minimum)
        .contentShape(Rectangle())
        .onTapGesture { self.onSelectEvent?(event) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(self.onSelectEvent == nil ? [] : .isButton)
    }

    /// Start time, with the day before it when the session is not today
    /// (avoids a false "today" impression).
    private func time(for event: Event) -> some View {
        let isToday = Calendar.current.isDate(event.start, inSameDayAs: self.pinnedNow ?? Date())
        return VStack(alignment: .leading, spacing: 1) {
            if isToday == false {
                Text(verbatim: SessionTiming.dayFormatter.string(from: event.start))
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            Text(verbatim: StudAppTimeFormat.clock(event.start))
                .font(StudAppFont.lato(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .monospacedDigit()
        }
    }

    private func colourBar(for event: Event) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(StudAppColor.courseGroupColor(self.colorGroup(of: event)))
            .frame(width: 4)
            .frame(maxHeight: .infinity)
            .accessibilityHidden(true)
    }

    private func details(for event: Event) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            StudAppHyphenatedText(EventTitleCleaner.clean(event.title), size: 15, relativeTo: .subheadline)
                .foregroundStyle(.primary)
            if event.isCancelled {
                CancelledSessionMark()
            }
            if let location = event.location, location.isEmpty == false {
                Text(verbatim: location)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Widest time column among the rows of one block.
private struct TimeColumnWidthKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        guard let next = nextValue() else { return }
        value = max(value ?? 0, next)
    }
}

#if DEBUG

    #Preview("TodayWidget – Heute") {
        TodayWidget(events: [.previewVorlesungHeute, .previewUebungHeute], onTap: {})
            .padding()
    }

    #Preview("TodayWidget – Nächste Woche") {
        TodayWidget(events: [.previewKlausurMorgen], onTap: {})
            .padding()
    }

    #Preview("TodayWidget – Gemischt") {
        TodayWidget(events: [.previewVorlesungHeute, .previewKlausurMorgen], onTap: {})
            .padding()
    }

    #Preview("TodayWidget – Empty") {
        TodayWidget(events: [], onTap: {})
            .padding()
    }

#endif
