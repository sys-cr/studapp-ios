//
//  AnnouncementDetailView.swift
//  App / Features / Announcements
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Detail view of an announcement.
//
//  Layout: unified nav bar (back button leading, empty title slot),
//  hero card (topic + dot + relative timestamp + absolute date),
//  body card (sanitized HTML), and an optional expiry card when the
//  announcement has an `expire` date. Same liquid-glass card rhythm
//  as the message detail view so push detail screens read as one
//  family across the app.
//
//  The body is rendered by ``SafeHtmlBodyView`` (WKWebView with JS
//  disabled + CSP `default-src 'none'`). Sanitization in
//  ``HtmlBodySanitizer`` is the first, the WKWebView setup the
//  second line of defense.
//
//  Lecturers and tutors of the course get "Edit" and "Delete" in the
//  header menu when the host passes an ``AnnouncementEditingContext``.
//  A save shows the new text in place; a delete pops the detail.
//
//  A11y:
//    - Topic is `accessibilityHeading(.h1)`
//    - Date has its own element for VoiceOver jump
//    - Body is scrollable, font is dynamic
//

import StudIpCore
import StudIpUI
import SwiftUI

struct AnnouncementDetailView: View {
    @Environment(\.dismiss) private var dismiss

    /// Shown announcement – starts as the passed one, follows saves.
    @State private var announcement: Announcement

    /// Edit / delete; `nil` when the user may not change announcements.
    @State private var actions: AnnouncementActionsModel?

    /// Called once on first appearance so the parent (typically
    /// ``AnnouncementsRootView``) can record the announcement as
    /// read. `nil` for previews / read-only contexts.
    private let onAppear: (() -> Void)?

    /// Passes a save or delete on to the screen that owns the list.
    private let onChange: ((AnnouncementChange) -> Void)?

    init(
        announcement: Announcement,
        onAppear: (() -> Void)? = nil,
        editing: AnnouncementEditingContext? = nil,
        onChange: ((AnnouncementChange) -> Void)? = nil
    ) {
        self._announcement = State(initialValue: announcement)
        self._actions = State(initialValue: editing.map(AnnouncementActionsModel.init(context:)))
        self.onAppear = onAppear
        self.onChange = onChange
    }

    var body: some View {
        StudAppContent(
            title: "feat.announcements.detail.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.announcements.list.title",
                    a11yLabel: "feat.announcements.detail.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            trailing: { self.actionsMenu }
        ) {
            self.heroCard
            self.bodyCard
            if let expire = self.announcement.expire {
                self.expiryCard(expire: expire, isExpired: self.announcement.isExpired)
            }
        }
        .announcementActions(self.actions)
        .task {
            self.actions?.onChange = { change in
                if case let .updated(saved) = change { self.announcement = saved }
                self.onChange?(change)
                if case .deleted = change { self.dismiss() }
            }
            self.onAppear?()
        }
        // Handoff – advertises the open announcement to
        // nearby Apple devices. Topic is the bubble title; the body
        // is intentionally not part of the userInfo.
        .handoffActivity(
            HandoffActivity(category: .announcement, id: self.announcement.id, displayTitle: self.announcement.topic),
            for: .announcement
        )
    }

    @ViewBuilder
    private var actionsMenu: some View {
        if let actions {
            StudAppHeaderActionMenu {
                AnnouncementActionButtons(model: actions, announcement: self.announcement)
            }
        }
    }

    // MARK: - Cards

    /// Hero card: brand-color dot (visual anchor matching the home
    /// widget's unread indicator), topic as a 22-pt title, and a
    /// secondary line with the relative + absolute publication date.
    /// Course context is intentionally not shown – push navigation
    /// from the announcement widget always implies "you came from
    /// this seminar's context", and the bare topic reads cleanest.
    private var heroCard: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.xs) {
                Circle()
                    .fill(StudAppColor.brand)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                StudAppRelativeTimestamp(date: self.announcement.chdate, action: .received)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }

            Text(verbatim: self.announcement.topic)
                .font(StudAppFont.title2)
                .foregroundStyle(.primary)
                .lineLimit(4)
                .accessibilityAddTraits(.isHeader)

            Text(self.announcement.chdate, style: .date)
                .font(StudAppFont.caption)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(self.cardBackground)
    }

    /// Body card: liquid-glass material around the sanitized HTML
    /// renderer.
    private var bodyCard: some View {
        SafeHtmlBodyView(html: self.announcement.bodyHtml)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
            .background(self.cardBackground)
            .accessibilityLabel(Text("feat.announcements.detail.body.a11y_label"))
            .accessibilityValue(Text(verbatim: self.announcement.bodyPlain))
    }

    /// Expiry card – only when the announcement carries an `expire`
    /// date. Orange tint when still valid (heads-up), red tint when
    /// already expired (status carried by icon + text + background,
    /// not color alone).
    @ViewBuilder
    private func expiryCard(expire: Date, isExpired: Bool) -> some View {
        let tint: Color = isExpired ? StudAppColor.warning : .orange
        HStack(spacing: Spacing.m) {
            Image(systemName: isExpired ? "exclamationmark.circle.fill" : "calendar.badge.clock")
                .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if isExpired {
                    Text("feat.announcements.detail.expired")
                        .font(StudAppFont.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                } else {
                    Text(
                        "feat.announcements.detail.visible_until \(expire.formatted(date: .abbreviated, time: .omitted))"
                    )
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                }
                Text("feat.announcements.detail.visible_until.hint")
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s + 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.30), lineWidth: 0.5)
        )
    }

    /// Shared card chrome: ultraThinMaterial fill, hairline secondary
    /// border, soft shadow. Matches the body card pattern on
    /// MessageDetailView and the WidgetCard family on the home cover.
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
}
