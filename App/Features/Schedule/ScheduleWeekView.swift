//
//  ScheduleWeekView.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Week view UI for the timetable: a Mon–Fri template of the recurring
//  slots of one semester. No dates, no week navigation – dated
//  appointments live in the events list.
//
//  Architecture:
//    - `ScheduleWeekRenderModel` is a **platform-neutral** render
//      model – the real VM projects ``ScheduleSlot`` records (from
//      the repo) onto this model.
//    - ``ScheduleWeekView`` is a **thin** view: no business logic,
//      only layout. The time math (minutes since 08:00) is the
//      caller's job.
//    - Layout constants in ``ScheduleWeekLayout`` – one place for
//      hour-row height / time-gutter width / padding.
//
//  Constraints:
//    - 375 pt minimum width – 5 day columns x 60 pt + 44 pt
//      time gutter = 344 pt. Stress test 320 pt: 5 x 55 pt +
//      44 pt = 319 pt.
//    - VoiceOver order chronological (weekday x start minute) –
//      precomputed in the render model as ``Block/voiceOverLabel``.
//    - Status never by color alone – the course color exists +
//      title; today's weekday is marked by a filled pill, not just tint.
//    - Overlapping slots stand side by side; the render model carries
//      the lanes. PDF and print use this view, so they show them too.
//    - Per-frame budget – the render path is O(blocks) without
//      nested layouts, hot-path friendly.
//

import StudIpCore
import StudIpUI
import SwiftUI
import UIKit

// MARK: - Layout constants

enum ScheduleWeekLayout {
    /// Width of the time gutter column on the left (hour labels).
    static let timeGutterWidth: CGFloat = 44

    /// Minimum width of a day column. 5 x 60 + 44 = 344 pt → fits 375 pt.
    static let dayMinWidth: CGFloat = 60

    /// Minimum column width once the weekend shows: 7 x 44 + 44 = 352 pt
    /// still fits 375 pt instead of pushing Sunday off screen.
    static let compactDayMinWidth: CGFloat = 44

    /// Minimum width of one column for `count` columns.
    static func dayMinWidth(columns count: Int) -> CGFloat {
        count > 5 ? self.compactDayMinWidth : self.dayMinWidth
    }

    /// Height of **one** hour row – drives the pixels per minute.
    static let hourRowHeight: CGFloat = 44

    /// Default grid range 08:00–20:00; the render model widens it when a
    /// slot starts earlier or ends later (`ScheduleWeekRenderModel/firstHour`).
    static let firstHour = 8

    /// Default grid end (= 12 visible hours).
    static let lastHour = 20

    /// Height of the week header row (Mon–Fri + date).
    static let weekdayHeaderHeight: CGFloat = 56

    /// Minimum height of a slot block so that very short slots are
    /// still visibly rendered (e.g. a 15-minute office hour).
    static let blockMinHeight: CGFloat = 26

    /// Inner inset of slot blocks from the column edge so two
    /// adjacent days keep a visible hairline.
    static let blockHorizontalInset: CGFloat = 2

    /// Inner inset of the block content from the block edge
    /// (title/location).
    static let blockContentPadding: CGFloat = 6
}

// MARK: - Week view

struct ScheduleWeekView: View {
    let model: ScheduleWeekRenderModel

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Tap on a slot block – the caller opens the course.
    var onSelectBlock: (ScheduleWeekRenderModel.Block) -> Void = { _ in }

    /// Long press on a course-bound block – the caller offers the colour
    /// of that course. `nil` (and personal entries) show no menu.
    var onChangeColor: ((ScheduleWeekRenderModel.Block) -> Void)?

    /// "Try again" in the error state.
    var onRetry: @Sendable () async -> Void = {}

    /// PDF render mode for `SchedulePDFRenderer`. When `true`:
    ///   - No `ScrollView` (in `ImageRenderer` it would only render the
    ///     visible viewport and clip events).
    ///   - `daysOverlay` uses a fixed column width instead of
    ///     `GeometryReader` (offscreen rendering yields unreliable
    ///     `geo.size` values → slots at x=0 with dayWidth=0 = invisible).
    ///   - Reduced hour-row height so the whole grid fits one A4
    ///     landscape page.
    var pdfMode: Bool = false

    /// In PDF mode the total width of the day grid (without the time
    /// gutter) must be known so `daysOverlay` works without
    /// `GeometryReader`.
    /// `nil` → live-view path with `GeometryReader`.
    var pdfDaysContentWidth: CGFloat?

    /// Effective hour height – reduced in the PDF so the header + grid
    /// fit the A4 landscape inner height: 12 x 40 = 480 < 595 - 24 - 56 - 1
    /// = 514, and a grid widened for early or late slots shrinks to the
    /// same 480 pt.
    private var effectiveHourRowHeight: CGFloat {
        guard self.pdfMode else { return ScheduleWeekLayout.hourRowHeight }
        return min(40, 480 / CGFloat(max(1, self.hourCount)))
    }

    /// Number of hour rows on the grid.
    private var hourCount: Int {
        self.model.lastHour - self.model.firstHour
    }

    /// Pixels per minute based on the effective hour height.
    private var effectivePixelsPerMinute: CGFloat {
        self.effectiveHourRowHeight / 60
    }

    /// Y position of a slot in pixels.
    private func effectiveY(forMinutes m: Int) -> CGFloat {
        CGFloat(m) * self.effectivePixelsPerMinute
    }

    /// Block height in pixels.
    private func effectiveHeight(
        of block: ScheduleWeekRenderModel.Block, in day: ScheduleWeekRenderModel.DayColumn
    ) -> CGFloat {
        let minimum = ScheduleWeekLayout.blockMinHeight / self.effectivePixelsPerMinute
        return CGFloat(day.displayedMinutes(of: block, atLeast: Int(minimum))) * self.effectivePixelsPerMinute
    }

    /// Height a block needs to show `lines` below its title. The page is
    /// lower than the screen, so it sets them smaller and closer.
    private func height(forDetailLines lines: Int) -> CGFloat {
        self.pdfMode ? 19 + 11 * CGFloat(lines) : 28 + 16 * CGFloat(lines)
    }

    private var detailFont: Font {
        self.pdfMode ? StudAppFont.lato(size: 9, weight: .regular) : StudAppFont.footnote
    }

    /// The page keeps its look on every day, so it marks none.
    private func isHighlighted(_ day: ScheduleWeekRenderModel.DayColumn) -> Bool {
        day.isToday && self.pdfMode == false
    }

    var body: some View {
        VStack(spacing: 0) {
            self.weekdayHeaderRow
            Divider()
            self.content
        }
        .background(StudAppColor.background)
    }

    // MARK: - Weekday header

    private var weekdayHeaderRow: some View {
        HStack(spacing: 0) {
            // Time-gutter spacer (same width as below)
            Color.clear
                .frame(width: ScheduleWeekLayout.timeGutterWidth)

            ForEach(self.model.days) { day in
                // Weekday only – the timetable is a template of recurring
                // slots, not a concrete week. Today's weekday gets a
                // brand pill (white text on brand, not colour alone).
                Text(verbatim: day.dayShort)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    // Two letters must never collapse to "…" at the largest
                    // text sizes; shrink instead.
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(self.isHighlighted(day) ? .white : .primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(self.isHighlighted(day) ? StudAppColor.brand : .clear)
                    )
                    .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                    .accessibilityAddTraits(day.isToday ? [.isHeader, .isSelected] : .isHeader)
            }
        }
        .frame(height: ScheduleWeekLayout.weekdayHeaderHeight)
    }

    // MARK: - Content (loading / empty / error / grid)

    @ViewBuilder
    private var content: some View {
        switch self.model.state {
        case .loading:
            self.loadingPlaceholder
        case let .error(key):
            self.errorPlaceholder(messageKey: key)
        case .loaded:
            if self.model.days.allSatisfy(\.blocks.isEmpty) {
                self.emptyPlaceholder
            } else {
                self.timeGrid
            }
        }
    }

    // MARK: - Time grid

    private var timeGrid: some View {
        // PDF render: no ScrollView. `ImageRenderer` only renders a
        // ScrollView's visible viewport → slots would be clipped or
        // missing when the fixed frame height < content height. In PDF
        // mode the grid is drawn directly with reduced hour height.
        Group {
            if self.pdfMode {
                self.timeGridInner
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    self.timeGridInner
                }
            }
        }
    }

    /// Inner HStack with time gutter + grid – shared between the
    /// live-view path (in `ScrollView`) and the PDF render path (direct).
    private var timeGridInner: some View {
        HStack(alignment: .top, spacing: 0) {
            self.timeGutter
            ZStack(alignment: .topLeading) {
                self.gridBackground
                self.daysOverlay
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: self.gridHeight)
    }

    /// Left column with hour labels (08, 09, …, 19).
    private var timeGutter: some View {
        VStack(spacing: 0) {
            ForEach(0 ..< self.hourCount, id: \.self) { offset in
                let hour = self.model.firstHour + offset
                HStack {
                    Text(verbatim: String(format: "%02d", hour))
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, Spacing.xs)
                    Spacer(minLength: 0)
                }
                .frame(height: self.effectiveHourRowHeight, alignment: .top)
                .accessibilityHidden(true) // hour axis is visual; slots carry their own a11y labels
            }
        }
        .frame(width: ScheduleWeekLayout.timeGutterWidth)
    }

    /// Hairline hour dividers as background.
    private var gridBackground: some View {
        VStack(spacing: 0) {
            ForEach(0 ..< self.hourCount, id: \.self) { _ in
                Divider()
                    .opacity(0.5)
                Spacer(minLength: 0)
                    .frame(height: self.effectiveHourRowHeight - 0.5)
            }
            Divider().opacity(0.5)
        }
    }

    /// Day columns (Mon–Fri, plus the weekend when used). Live: `GeometryReader` with dynamic column
    /// width. PDF: fixed width from `pdfDaysContentWidth` –
    /// `GeometryReader` is unreliable in the `ImageRenderer` offscreen
    /// path (geo.size can be 0 → slots at x=0/width=0 = invisible).
    @ViewBuilder
    private var daysOverlay: some View {
        if let pdfWidth = pdfDaysContentWidth {
            self.daysOverlayContent(
                dayWidth: max(
                    ScheduleWeekLayout.dayMinWidth(columns: self.model.days.count),
                    pdfWidth / CGFloat(self.model.days.count)
                )
            )
        } else {
            GeometryReader { geo in
                self.daysOverlayContent(
                    dayWidth: max(
                        ScheduleWeekLayout.dayMinWidth(columns: self.model.days.count),
                        geo.size.width / CGFloat(self.model.days.count)
                    )
                )
            }
        }
    }

    /// Actual column/block layout logic – free of `GeometryReader`
    /// so it works in both the live and the PDF path.
    private func daysOverlayContent(dayWidth: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(self.model.days.enumerated()), id: \.element.id) { index, day in
                ZStack(alignment: .topLeading) {
                    ForEach(day.blocks) { block in
                        let laneWidth = dayWidth / CGFloat(block.laneCount)
                        self.blockView(
                            block, width: laneWidth, height: self.effectiveHeight(of: block, in: day)
                        )
                        .offset(
                            x: laneWidth * CGFloat(block.lane),
                            y: self.effectiveY(forMinutes: block.startMinutes)
                        )
                    }
                }
                .frame(width: dayWidth, height: self.gridHeight, alignment: .topLeading)
                .offset(x: dayWidth * CGFloat(index), y: 0)
            }
            // Vertical hairlines between the day columns.
            ForEach(1 ..< self.model.days.count, id: \.self) { i in
                Divider()
                    .frame(width: 0.5, height: self.gridHeight)
                    .opacity(0.4)
                    .offset(x: dayWidth * CGFloat(i), y: 0)
            }
        }
    }

    /// A single slot block. `width` is that of its day column, or its share
    /// of it next to overlapping slots.
    private func blockView(
        _ block: ScheduleWeekRenderModel.Block,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let courseColor = StudAppColor.courseGroupColor(block.colorGroup)
        let textColor = StudAppColor.courseTextColor(block.colorGroup)
        let usableWidth = width - 2 * ScheduleWeekLayout.blockHorizontalInset
        let isTight = block.laneCount > 1 || self.pdfMode || height < 30
        // Narrower, room and rhythm would be nothing but an ellipsis.
        let showsDetails = usableWidth >= 40
        let intervalHint = Self.intervalHint(weeks: block.weekInterval)
        let a11yLabel = [block.voiceOverLabel, intervalHint].compactMap(\.self).joined(separator: ", ")

        return VStack(alignment: .leading, spacing: 1) {
            // Pre-broken lines with syllable hyphens; VoiceOver reads the full
            // title from the label set below.
            Text(verbatim: self.blockTitle(block, width: usableWidth))
                .font(Self.blockTitleFont)
                .foregroundStyle(textColor)
                .lineLimit(block.laneCount > 1 ? nil : 2)
                .truncationMode(.tail)
                .minimumScaleFactor(height < 20 ? 0.5 : 0.8)
                .layoutPriority(1)
            if let location = block.location, height >= self.height(forDetailLines: 1), showsDetails {
                Text(verbatim: location)
                    .font(self.detailFont)
                    .foregroundStyle(textColor)
                    .lineLimit(1)
            }
            if let intervalHint, height >= self.height(forDetailLines: 2), showsDetails {
                Text(verbatim: intervalHint)
                    .font(self.detailFont.italic())
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Self.horizontalPadding(of: block))
        .padding(.vertical, isTight ? 2 : ScheduleWeekLayout.blockContentPadding)
        // The grid cannot grow sideways, so block text scales up to ~1.3x only;
        // the full title stays in the accessibility label and the course detail.
        .dynamicTypeSize(...Self.blockMaxDynamicTypeSize)
        .frame(width: usableWidth, height: height, alignment: .topLeading)
        .clipped()
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(courseColor)
        )
        .padding(.leading, ScheduleWeekLayout.blockHorizontalInset)
        .contentShape(Rectangle())
        .onTapGesture { self.onSelectBlock(block) }
        .contextMenu {
            if let onChangeColor, block.courseId != nil, self.pdfMode == false {
                Button { onChangeColor(block) } label: {
                    Label("feat.courses.color.menu", systemImage: "paintpalette")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: a11yLabel))
        .accessibilityAddTraits(.isButton)
    }

    /// Slots side by side need the room for their text.
    private static func horizontalPadding(of block: ScheduleWeekRenderModel.Block) -> CGFloat {
        block.laneCount > 1 ? 2 : ScheduleWeekLayout.blockContentPadding
    }

    /// Point size of the block title at the default content size.
    private static let blockTitleSize: CGFloat = 12

    /// Block title font; ``blockTitle(_:width:)`` measures with its UIKit twin.
    private static let blockTitleFont = StudAppFont.lato(size: blockTitleSize, weight: .semibold)

    /// Largest Dynamic Type size inside slot blocks (~1.3x default).
    private static let blockMaxDynamicTypeSize = DynamicTypeSize.xxLarge

    /// Block title laid out into lines for the column width, long words
    /// hyphenated. German rules: course titles follow the institution's
    /// language, not the device's.
    private func blockTitle(_ block: ScheduleWeekRenderModel.Block, width blockWidth: CGFloat) -> String {
        let font = StudAppFont.latoUIFont(
            size: Self.blockTitleSize,
            weight: .semibold,
            textStyle: .caption1,
            dynamicTypeSize: min(self.dynamicTypeSize, Self.blockMaxDynamicTypeSize)
        )
        let textWidth = blockWidth - 2 * Self.horizontalPadding(of: block)
        return Hyphenation.lines(
            of: EventTitleCleaner.clean(block.title),
            maxWidth: textWidth,
            locale: Locale(identifier: "de"),
            measure: { ($0 as NSString).size(withAttributes: [.font: font]).width }
        )
        .joined(separator: "\n")
    }

    /// "Every other week" / "Every n weeks" for non-weekly slots.
    static func intervalHint(weeks: Int) -> String? {
        switch weeks {
        case ...1: nil
        case 2: String(localized: "feat.schedule.week.slot.interval.biweekly")
        default: String(localized: "feat.schedule.week.slot.interval.every_n_weeks \(weeks)")
        }
    }

    private var gridHeight: CGFloat {
        CGFloat(self.model.totalMinutes) * self.effectivePixelsPerMinute
    }
}
