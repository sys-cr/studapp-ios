//
//  ForumHomeWidget.swift
//  App / Features / Home / Widgets
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Home widget with the discussions of all current courses that were posted
//  in last. A row opens its discussion, everything else the forums of all
//  courses.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct ForumHomeWidget: View {
    let viewModel: ForumOverviewViewModel
    /// Changes with every pull-to-refresh of the home tab.
    var refreshCount = 0
    let onOpenForums: () -> Void
    let onSelectDiscussion: (ForumDiscussion) -> Void

    private static let rowCount = 3

    var body: some View {
        // Heading and rows are buttons of their own, so VoiceOver reaches each
        // discussion; the tap gesture covers the space between them.
        WidgetCard(title: "feat.home.forum.title", onHeaderTap: self.onOpenForums) {
            self.content
        }
        .onTapGesture(perform: self.onOpenForums)
        .accessibilityIdentifier("home.widget.forum")
        .task { await self.viewModel.appearAsWidget() }
        .onChange(of: self.refreshCount) { Task { await self.viewModel.load() } }
        .onReceive(NotificationCenter.default.publisher(for: HiddenAuthorsStore.didChangeNotification)) { _ in
            Task { await self.viewModel.applyHiddenPeople() }
        }
    }

    @ViewBuilder private var content: some View {
        switch self.viewModel.viewState {
        case .loading: ProgressView().frame(maxWidth: .infinity)
        case .loaded: self.discussions
        case .webOnly: self.note("feat.forum.overview.web_only.title")
        case .error: self.note("feat.home.forum.error")
        }
    }

    @ViewBuilder private var discussions: some View {
        let latest = Array(self.viewModel.visibleDiscussions.prefix(Self.rowCount))
        if latest.isEmpty {
            self.note("feat.home.forum.empty")
        } else {
            VStack(spacing: 0) {
                ForEach(latest) { discussion in
                    if discussion.id != latest.first?.id {
                        Divider().padding(.leading, Spacing.s)
                    }
                    self.button(for: discussion)
                }
            }
        }
    }

    private func button(for discussion: ForumDiscussion) -> some View {
        Button {
            self.viewModel.willOpen(discussion)
            self.onSelectDiscussion(discussion)
        } label: {
            ForumHomeRow(
                discussion: discussion,
                courseTitle: self.viewModel.courseTitle(of: discussion),
                unreadCount: self.viewModel.unreadCount(of: discussion)
            )
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("feat.home.forum.row.a11y_hint"))
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(StudAppFont.subheadline)
            .foregroundStyle(StudAppColor.textSecondary)
            .padding(.vertical, Spacing.xxs)
    }
}

/// One discussion in two lines: the title with the unread count, below it the
/// course with the time. An unread one carries the dot and a bold title. At
/// the accessibility text sizes the time takes a line of its own.
private struct ForumHomeRow: View {
    let discussion: ForumDiscussion
    let courseTitle: String?
    let unreadCount: Int

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isUnread: Bool {
        self.unreadCount > 0
    }

    private var isLargeText: Bool {
        self.dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Circle()
                .fill(self.isUnread ? StudAppColor.brand : .clear)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                self.titleLine
                self.courseLine
            }
        }
        .frame(minHeight: HitTarget.minimum)
        .padding(.vertical, Spacing.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text(verbatim: self.discussion.title)
                .font(StudAppFont.subheadline.weight(self.isUnread ? .semibold : .regular))
                .foregroundStyle(.primary)
                .lineLimit(self.isLargeText ? 2 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if self.isUnread {
                Text(verbatim: "\(self.unreadCount)")
                    .font(StudAppFont.footnote.weight(.semibold))
                    .foregroundStyle(StudAppColor.brand)
                    .fixedSize()
                    .accessibilityLabel(Text("feat.forum.unread.a11y \(self.unreadCount)"))
            }
        }
    }

    /// The course gives way to the time, which is never cut.
    private var courseLine: some View {
        let layout = self.isLargeText
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
        return layout {
            Text(verbatim: self.courseTitle ?? "")
                .font(StudAppFont.footnote)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            StudAppRelativeTimestamp(date: self.discussion.sortDate, action: .received)
                .font(StudAppFont.caption)
                .lineLimit(self.isLargeText ? nil : 1)
                .fixedSize(horizontal: self.isLargeText == false, vertical: true)
        }
        .foregroundStyle(StudAppColor.textSecondary)
    }
}
