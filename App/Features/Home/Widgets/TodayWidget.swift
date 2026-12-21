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

    /// The sessions as one grid, so day and time, the colour bar and the
    /// text start on the same line in every row.
    private func rows(_ events: [Event]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) {
            ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                if index > 0 {
                    Divider().gridCellColumns(3)
                }
                self.row(for: event)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(for event: Event) -> some View {
        let isToday = Calendar.current.isDate(event.start, inSameDayAs: self.pinnedNow ?? Date())
        return GridRow {
            // Date only when not today – avoids a false "today" impression.
            VStack(alignment: .leading, spacing: 1) {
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
            .gridColumnAlignment(.leading)
            RoundedRectangle(cornerRadius: 2)
                .fill(StudAppColor.courseGroupColor(self.colorGroup(of: event)))
                .frame(width: 4)
                .frame(maxHeight: .infinity)
                .accessibilityHidden(true)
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
        .contentShape(Rectangle())
        .onTapGesture { self.onSelectEvent?(event) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(self.onSelectEvent == nil ? [] : .isButton)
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
