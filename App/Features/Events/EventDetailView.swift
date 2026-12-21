//
//  EventDetailView.swift
//  App / Features / Events
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Detail view of an event.
//
//  Layout: unified push-detail nav bar with a leading back button to
//  "Termine", a hero card with title + metadata, an optional body
//  card for the sanitized description. Cards share the liquid-glass
//  chrome with `MessageDetailView`, `AnnouncementDetailView`, and
//  `CourseDetailView` so push detail screens read as one family.
//
//  The description is rendered through ``SafeHtmlBodyView`` (WKWebView
//  with JS off + CSP). Defense in depth: ``HtmlBodySanitizer`` is
//  line 1, WKWebView configuration is line 2.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct EventDetailView: View {
    @Environment(\.dismiss) private var dismiss

    let event: Event

    /// Optional callback for "tap on the title opens the course
    /// detail view". Set by the surrounding NavigationStack (e.g.
    /// ``EventsRootView``) and only triggered when `Event/courseId`
    /// is set (i.e. the event belongs to a course – global university
    /// events have `courseId == nil` and keep the plain title).
    var onSelectCourse: ((String) -> Void)?

    /// `true` when the title is rendered as a button (the event
    /// belongs to a course **and** the caller passed in a course
    /// selector).
    private var isTitleTappable: Bool {
        self.event.courseId != nil && self.onSelectCourse != nil
    }

    var body: some View {
        StudAppContent(
            title: "feat.events.detail.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.events.detail.back.title",
                    a11yLabel: "feat.events.detail.back.a11y_label",
                    action: { self.dismiss() }
                )
            }
        ) {
            self.heroCard
            if self.event.descriptionHtml.isEmpty == false {
                self.bodyCard
            }
        }
        // Handoff – surface the open event to nearby
        // Apple devices.
        .handoffActivity(
            HandoffActivity(category: .event, id: self.event.id, displayTitle: self.event.title),
            for: .event
        )
    }

    // MARK: - Hero card

    /// Hero: title (tappable to course when applicable), then a
    /// metadata block with the time range, duration, location,
    /// categories, and a status pill.
    private var heroCard: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            self.titleView
            self.metadataBlock
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(self.cardBackground)
    }

    @ViewBuilder
    private var titleView: some View {
        let displayTitle = EventTitleCleaner.clean(self.event.title)
        if self.isTitleTappable, let courseId = event.courseId {
            Button {
                self.onSelectCourse?(courseId)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                    Text(verbatim: displayTitle)
                        .font(StudAppFont.lato(size: 22, weight: .bold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                    Image(systemName: "chevron.right")
                        .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityHint(Text("feat.events.detail.title.course_link.a11y_hint"))
        } else {
            Text(verbatim: displayTitle)
                .font(StudAppFont.lato(size: 22, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(4)
                .accessibilityAddTraits(.isHeader)
        }
    }

    // MARK: - Metadata block

    private var metadataBlock: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            self.metadataRow(
                icon: "clock",
                primary: self.timeRangeText,
                secondary: self.durationText
            )

            if let location = event.location, location.isEmpty == false {
                // The place may become a menu (map, room finder), so it
                // is not a plain metadata row.
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Image(systemName: "mappin.and.ellipse")
                        .imageScale(.small)
                        .foregroundStyle(StudAppColor.brand)
                        .frame(width: 20, alignment: .center)
                        .accessibilityHidden(true)
                    EventPlaceView(event: self.event)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(.primary)
                }
            }

            if !self.event.categories.isEmpty {
                self.metadataRow(
                    icon: "tag",
                    primary: self.event.categories.joined(separator: ", "),
                    secondary: nil
                )
            }

            if self.event.isCancelled {
                CancelledSessionMark()
            } else if self.event.isOngoing {
                self.ongoingBadge
            } else if self.event.isUpcoming == false {
                self.pastBadge
            }
        }
    }

    private func metadataRow(
        icon: String,
        primary: String,
        secondary: String?
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Image(systemName: icon)
                .imageScale(.small)
                .foregroundStyle(StudAppColor.brand)
                .frame(width: 20, alignment: .center)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: primary)
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(.primary)
                if let secondary {
                    Text(verbatim: secondary)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
        }
    }

    /// Status never by color alone – icon + text + background color.
    private var ongoingBadge: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: "circle.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text("feat.events.detail.ongoing")
                .font(StudAppFont.footnote.weight(.semibold))
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .background(StudAppColor.success.opacity(0.16), in: Capsule())
        .foregroundStyle(StudAppColor.successOnSurface)
    }

    private var pastBadge: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: "checkmark.circle.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text("feat.events.detail.past")
                .font(StudAppFont.footnote.weight(.semibold))
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .background(Color.secondary.opacity(0.16), in: Capsule())
        .foregroundStyle(StudAppColor.textSecondary)
    }

    // MARK: - Body card

    private var bodyCard: some View {
        SafeHtmlBodyView(html: self.event.descriptionHtml)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
            .background(self.cardBackground)
            .accessibilityLabel(Text("feat.events.detail.description.a11y_label"))
            .accessibilityValue(Text(verbatim: self.event.descriptionPlain))
    }

    // MARK: - Shared card chrome

    private var cardBackground: some View {
        ZStack {
            Color.clear
                .studAppMaterialBackground(
                    .ultraThin,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.05), radius: 10, x: 0, y: 3)
    }

    // MARK: - Formatting

    private static let dateTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .full
        df.timeStyle = .short
        return df
    }()

    private var timeRangeText: String {
        let calendar = Calendar.current
        if calendar.isDate(self.event.start, inSameDayAs: self.event.end) {
            return "\(Self.dateTimeFormatter.string(from: self.event.start)) – \(StudAppTimeFormat.clock(self.event.end))"
        } else {
            return "\(Self.dateTimeFormatter.string(from: self.event.start)) – \(Self.dateTimeFormatter.string(from: self.event.end))"
        }
    }

    private var durationText: String? {
        let minutes = Int(event.duration / 60)
        guard minutes > 0 else { return nil }
        if minutes < 60 {
            return String(localized: "feat.events.detail.duration.minutes \(minutes)")
        }
        let hours = minutes / 60
        let rest = minutes % 60
        if rest == 0 {
            return String(localized: "feat.events.detail.duration.hours \(hours)")
        }
        return String(localized: "feat.events.detail.duration.hours_minutes \(hours) \(rest)")
    }
}
