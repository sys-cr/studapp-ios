//
//  EventsView.swift
//  App / Features / Events
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Timeline list of Stud.IP events.
//
//  Layout principles:
//    - Day sections with sticky headers (today / tomorrow / weekday+date)
//    - "Today" section visually highlighted: bold + accent color + dot
//      icon (status never via color alone)
//    - Per event: start time, title, location, duration hint for
//      multi-day events
//
//  Constraints:
//    - Full VoiceOver, hit targets ≥ 44 pt
//    - 375 pt without overflow, stress test 320 pt
//    - All user-facing strings in `Localizable.xcstrings`
//    - Today highlight = bold + icon + accent color (3 channels)
//

import StudIpCore
import StudIpUI
import SwiftUI

struct EventsView: View {
    let state: EventsViewState
    let onSelect: (Event) -> Void
    let onRetry: @Sendable () async -> Void

    /// Counter the header menu increments for "jump to today". A counter
    /// rather than a flag, so picking the entry twice scrolls twice.
    var jumpTodayTrigger: Int = 0

    /// Passed when the header menu offers the same toggle, so the menu entry
    /// and the row at the bottom of the list cannot hold different answers.
    var showPastBinding: Binding<Bool>?

    /// Default false – the list opens at "next upcoming on top, then
    /// chronologically forward". The toggle row at the bottom appends
    /// past events when there are any.
    @State private var ownShowPastEvents: Bool = false

    private var showPastEvents: Binding<Bool> {
        self.showPastBinding ?? self.$ownShowPastEvents
    }

    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion

    /// Pins the past/future split for reference renders. Unset in the app,
    /// where the real clock decides. Without it a fixture has to be anchored
    /// to the real calendar to stay in the future, and its rendered date then
    /// moves on every day - the images go stale overnight on their own.
    @Environment(\.studAppPinnedNow) private var pinnedNow

    var body: some View {
        Group {
            switch self.state {
            case .loading:
                StudAppLoadingIndicator(
                    title: "feat.events.loading.message",
                    a11yLabel: "feat.events.loading.a11y_label"
                )
            case let .loaded(items):
                // Defensive de-duplication by `(id, start)` –
                // Stud.IP 6.2's `users/{id}/events` endpoint has been
                // observed to return the same event id for several
                // occurrences of the same weekly cycle on some
                // instances, and `upsertAll` is keyed only on `id`.
                // Combining with `start` lets every concrete
                // occurrence survive even if the server reuses ids.
                let unique = Self.deduplicated(items)
                if unique.isEmpty {
                    self.emptyView
                } else {
                    self.timelineList(EventsDaySection.grouping(unique))
                }
            case let .error(message):
                StudAppErrorState(
                    title: "feat.events.error.title",
                    message: LocalizedStringResource(String.LocalizationValue(message)),
                    retry: .init("feat.events.error.retry") {
                        await self.onRetry()
                    }
                )
            }
        }
        .navigationTitle(Text("feat.events.list.title"))
        .navigationBarTitleDisplayMode(.large)
    }

    /// Drops duplicates that share the same `(id, start)` key while
    /// preserving order. Server-issued duplicates with a divergent
    /// `start` survive (= same cycle, different occurrence).
    private static func deduplicated(_ events: [Event]) -> [Event] {
        var seen: Set<String> = []
        seen.reserveCapacity(events.count)
        var result: [Event] = []
        result.reserveCapacity(events.count)
        for event in events {
            let key = "\(event.id)|\(Int(event.start.timeIntervalSince1970))"
            if seen.insert(key).inserted {
                result.append(event)
            }
        }
        return result
    }

    /// The day sections on screen, and whether past events exist at all.
    /// Past days follow the upcoming ones when the user asked for them.
    private static func displayedSections(
        _ allSections: [EventsDaySection],
        showPast: Bool,
        now: Date
    ) -> (sections: [EventsDaySection], hasPast: Bool) {
        let buckets = EventsDaySection.splitByTime(allSections, now: now)
        return (showPast ? buckets.future + buckets.past : buckets.future, buckets.past.isEmpty == false)
    }

    /// What a calendar file of the list contains: the events on screen, in
    /// that order. A cancelled session says so in its title, as its row does.
    static func exportedEvents(_ events: [Event], showPast: Bool, now: Date = Date()) -> [Event] {
        let sections = EventsDaySection.grouping(self.deduplicated(events))
        return self.displayedSections(sections, showPast: showPast, now: now).sections
            .flatMap(\.events)
            .map { event in
                guard event.isCancelled else { return event }
                return Event(
                    id: event.id,
                    orgId: event.orgId,
                    courseId: event.courseId,
                    title: "\(event.title) (\(CancelledSessionMark.spokenPrefix))",
                    descriptionHtml: event.descriptionHtml,
                    descriptionPlain: event.descriptionPlain,
                    location: event.location,
                    categories: event.categories,
                    start: event.start,
                    end: event.end,
                    mkdate: event.mkdate,
                    chdate: event.chdate,
                    isCancelled: true
                )
            }
    }

    // MARK: - Subviews

    private var emptyView: some View {
        StudAppEmptyState(
            systemImage: "calendar",
            title: "feat.events.empty.title",
            description: "feat.events.empty.description",
            primaryAction: .init("feat.events.empty.retry") {
                await self.onRetry()
            }
        )
    }

    private func timelineList(_ allSections: [EventsDaySection]) -> some View {
        // Split each day's events into "not finished yet" (`end >= now`,
        // includes the ongoing slot) and "past" (`end < now`). The upper
        // part of the list renders future blocks ascending – so the next
        // upcoming event is always at the top – and the lower part
        // renders past blocks reverse-chronologically when the user opts
        // in via the toggle row.
        let (displayed, hasPastEvents) = Self.displayedSections(
            allSections,
            showPast: self.showPastEvents.wrappedValue,
            now: self.pinnedNow ?? Date()
        )

        return ScrollViewReader { proxy in
            List {
                if displayed.isEmpty, hasPastEvents {
                    self.noUpcomingHint
                }
                ForEach(displayed) { section in
                    Section {
                        // ForEach identity is the position: the server may
                        // reuse an id across days and even send the same
                        // event twice, and neither `id` nor the full hash
                        // is then unique – duplicates leave SwiftUI's
                        // diffing undefined.
                        ForEach(Array(section.events.enumerated()), id: \.offset) { _, event in
                            Button {
                                self.onSelect(event)
                            } label: {
                                EventListRow(event: event)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(
                                top: 2,
                                leading: Spacing.l,
                                bottom: 2,
                                trailing: Spacing.l
                            ))
                        }
                    } header: {
                        EventsDaySectionHeader(section: section)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                if hasPastEvents {
                    self.pastToggleRow
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: Spacing.m,
                            leading: Spacing.l,
                            bottom: Spacing.m,
                            trailing: Spacing.l
                        ))
                }
            }
            .listStyle(.plain)
            // iOS 17 SwiftUI lists carry a system-managed default section
            // spacing (~22pt) that dominates the visible gap between sections
            // and overrides the intended spacing hierarchy. With `.compact`
            // (or a fixed value) row insets + header padding take control.
            .listSectionSpacing(0)
            .scrollContentBackground(.hidden)
            // Today first, and the next upcoming day when today has nothing
            // left – jumping to a day that is not in the list would do
            // nothing at all, which is how this entry behaved before.
            .onChange(of: self.jumpTodayTrigger) { _, _ in
                let target = displayed.first { $0.bucket == .today } ?? displayed.first
                guard let target else { return }
                withAnimation(self.reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    proxy.scrollTo(target.id, anchor: .top)
                }
            }
        }
    }

    /// Hint row shown when there are only past events left and the
    /// user has the past toggle off – without this the list would
    /// look empty even though events exist; the toggle below is the
    /// next thing to read.
    private var noUpcomingHint: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "calendar.badge.checkmark")
                .imageScale(.medium)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            Text("feat.events.empty.title")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Spacing.m)
        .padding(.horizontal, Spacing.l)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Toggle row at the very bottom of the list. Tap promotes/demotes
    /// the past sections without leaving the page; we animate the
    /// content so the appearance doesn't snap.
    private var pastToggleRow: some View {
        Button {
            withAnimation(self.reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                self.showPastEvents.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: self.showPastEvents.wrappedValue ? "chevron.up.circle" : "clock.arrow.circlepath")
                    .imageScale(.medium)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text(self.showPastEvents.wrappedValue
                    ? "feat.events.list.hide_past"
                    : "feat.events.list.show_past")
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.vertical, Spacing.m)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: HitTarget.minimum)
            // Light text on a solid brand background – consistent with
            // the Messages / Courses / Announcements / Files load-more.
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(StudAppColor.brand)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Section header

/// Today's section: brand accent + bold + dot icon (3-channel signal).
/// Other days: subdued secondary.
///
/// Layout: label pill (left) + date (right) – `padding 12 16 4`.
/// Date format "Wednesday, 30 April" via
/// `Date.FormatStyle.weekday(.wide).day.month(.wide)`.
struct EventsDaySectionHeader: View {
    let section: EventsDaySection

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            if self.section.bucket == .today {
                Image(systemName: "circle.fill")
                    .imageScale(.small)
                    .foregroundStyle(StudAppColor.brand)
                    .accessibilityHidden(true)
            }

            self.label
                .font(StudAppFont.headline)
                .fontWeight(self.section.bucket == .today ? .bold : .semibold)
                .foregroundStyle(self.section.bucket == .today ? StudAppColor.brand : .primary)

            Spacer(minLength: Spacing.s)

            Text(self.section.day, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.top, 14)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Liquid-glass background so the sticky header **covers** the
        // event scrolling underneath instead of letting it show through;
        // a clear row background caused a sticky-overlap glitch.
        // `.regularMaterial` is more opaque than the event cards
        // (`.thinMaterial` indirectly) – the header must stand apart.
        .studAppMaterialBackground(.regular)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var label: some View {
        switch self.section.bucket {
        case .today: Text("feat.events.section.today")
        case .tomorrow: Text("feat.events.section.tomorrow")
        case .yesterday: Text("feat.events.section.yesterday")
        case .other: Text(self.section.day, format: .dateTime.weekday(.wide))
        }
    }
}

// MARK: - List row

/// Single event card:
///   - **Border-left** (4 pt) in **course color** (or `brand` for global
///     events)
///   - **Card background** `backgroundSecondary`
///   - **Now variant** (ongoing events, `event.isOngoing == true`):
///     `brand`-tinted background + border-left in `brand` + pulse pill
///     "Live" top-right (3-channel status signal: background color +
///     border color + text pill)
///
/// Layout: time column | body (title + location + categories) | chevron.
/// The time column is as wide as a time with two-digit hours, at least
/// 56 pt; at accessibility type sizes the times stand above the body.
struct EventListRow: View {
    let event: Event

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            // 8-pt course-color stripe – wide enough to make the
            // colour pairing readable at a glance.
            Rectangle()
                .fill(self.borderLeftColor)
                .frame(width: 8)

            // Content
            HStack(alignment: .top, spacing: Spacing.m) {
                self.bodyLayout {
                    self.timeColumn

                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(verbatim: EventTitleCleaner.clean(self.event.title))
                            .font(StudAppFont.body)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                            .lineLimit(2)

                        if self.event.isCancelled {
                            CancelledSessionMark()
                        }

                        if let location = event.location, location.isEmpty == false {
                            HStack(spacing: Spacing.xxs) {
                                Image(systemName: "mappin.and.ellipse")
                                    .imageScale(.small)
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                                Text(verbatim: location)
                                    .font(StudAppFont.subheadline)
                                    .foregroundStyle(StudAppColor.textSecondary)
                                    .lineLimit(1)
                            }
                        }

                        if !self.event.categories.isEmpty {
                            Text(verbatim: self.event.categories.joined(separator: " · "))
                                .font(StudAppFont.footnote)
                                .foregroundStyle(StudAppColor.textSecondary)
                                .lineLimit(1)
                        }

                        if self.isLive {
                            self.nowPill
                                .padding(.top, Spacing.xs)
                        }
                    }
                }

                Spacer(minLength: Spacing.s)

                Image(systemName: "chevron.right")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Spacing.m)
            .padding(.horizontal, Spacing.m)
        }
        .frame(minHeight: 88)
        // Card chrome (material + border + shadow) sits **before** the
        // clip shape, otherwise the shadow is clipped at the corner
        // radius. The extra brand border for ongoing events stays – it
        // is the third status channel (besides left border + live pill).
        .background(self.cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(
                    StudAppColor.brand.opacity(self.isLive ? 0.30 : 0),
                    lineWidth: 1
                )
        )
        // Clip shape comes AFTER background + overlay, otherwise the
        // course-color strip on the left edge escapes the card's corner
        // radius. The shadow on `cardBackground` still applies because
        // it renders beneath the clip shape.
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.accessibilityTitle))
        .accessibilityHint(Text("feat.events.row.a11y_hint"))
        .accessibilityAddTraits(.isButton)
    }

    /// Liquid-glass card chrome – `.ultraThinMaterial` + hairline
    /// border + soft shadow, identical to AnnouncementsView /
    /// MessagesView / CoursesView / AllFilesByCourseView. Ongoing
    /// events additionally get a brand-tinted wash to signal live
    /// status via background tint (besides the colored left border + pill).
    private var cardBackground: some View {
        ZStack {
            Color.clear
                .studAppMaterialBackground(
                    .ultraThin,
                    in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                )
            if self.isLive {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(StudAppColor.brand.opacity(0.12))
            }
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }

    /// Course color (deterministic) or brand for ongoing / global events.
    /// A cancelled session is never shown as running.
    private var isLive: Bool {
        self.event.isOngoing && self.event.isCancelled == false
    }

    private var borderLeftColor: Color {
        if self.isLive {
            return StudAppColor.brand
        }
        if let courseId = event.courseId, courseId.isEmpty == false {
            return StudAppColor.color(forCourseID: courseId)
        }
        return StudAppColor.brand
    }

    /// "Live" pill (brand bg, on-brand text + pulse dot).
    private var nowPill: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: "circle.fill")
                .studAppSymbolFont(size: 6, relativeTo: .caption2)
                .foregroundStyle(.white)
                .accessibilityHidden(true)
            Text("feat.events.detail.ongoing")
                .font(StudAppFont.caption.weight(.bold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xxs)
        .background(StudAppColor.brand, in: Capsule())
    }

    /// Times beside the body, or above it where the type is so large that
    /// both side by side leave neither enough room.
    private var bodyLayout: AnyLayout {
        self.dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.m))
    }

    /// Start above end, each on one line. The hidden sample keeps the column
    /// equally wide in every row, also with "AM" and "PM".
    private var timeColumn: some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: StudAppTimeFormat.clock(Self.widestTime))
                .font(StudAppFont.footnote.weight(.semibold))
                .hidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: StudAppTimeFormat.clock(self.event.start))
                    .font(StudAppFont.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(verbatim: StudAppTimeFormat.clock(self.event.end))
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 56, alignment: .leading)
    }

    /// 10:00 in the morning: two-digit hours in both clock formats.
    private static let widestTime = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: .now) ?? .now

    private var accessibilityTitle: String {
        let timeRange = "\(StudAppTimeFormat.clock(self.event.start))–\(StudAppTimeFormat.clock(self.event.end))"
        let location = self.event.location.map { ", \($0)" } ?? ""
        let cleanedTitle = EventTitleCleaner.clean(self.event.title)
        let cancelled = self.event.isCancelled ? "\(CancelledSessionMark.spokenPrefix), " : ""
        return "\(cancelled)\(timeRange): \(cleanedTitle)\(location)"
    }
}
