//
//  ForumOverviewView.swift
//  StudApp
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure presentation around a ``ForumOverviewViewModel``: search, scope and
//  the unread filter in the sub bar, below them one card per discussion with
//  the name of its course.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct ForumOverviewView: View {
    @Bindable var viewModel: ForumOverviewViewModel

    /// Opens a discussion.
    let onSelect: (ForumDiscussion) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StudAppContent(
            title: "feat.forum.list.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courses.detail.back.title",
                    a11yLabel: "feat.courses.detail.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            subBar: { self.subBar }
        ) {
            self.content
        }
        .task { await self.viewModel.appear() }
        .refreshable { await self.viewModel.load() }
        .onReceive(NotificationCenter.default.publisher(for: HiddenAuthorsStore.didChangeNotification)) { _ in
            Task { await self.viewModel.applyHiddenPeople() }
        }
    }

    // MARK: - Sub bar

    private var subBar: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
                TextField("feat.forum.overview.search", text: self.$viewModel.searchText)
                    .font(StudAppFont.body)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))

            Picker("feat.forum.overview.scope", selection: self.$viewModel.scope) {
                Text("feat.forum.overview.scope.all").tag(ForumOverviewScope.all)
                Text("feat.forum.overview.scope.mine").tag(ForumOverviewScope.mine)
                Text("feat.forum.overview.scope.subscribed").tag(ForumOverviewScope.subscribed)
            }
            .pickerStyle(.segmented)

            Toggle("feat.forum.list.unread_only", isOn: self.$viewModel.onlyUnread)
                .toggleStyle(.button)
                .tint(StudAppColor.accent)
                .font(StudAppFont.footnote)
        }
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch self.viewModel.viewState {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, Spacing.xl)
        case .loaded:
            self.discussions
        case .webOnly:
            StudAppEmptyState(
                systemImage: "globe",
                title: "feat.forum.overview.web_only.title",
                description: "feat.forum.overview.web_only.description"
            )
            .padding(.top, Spacing.xl)
        case .error:
            StudAppEmptyState(
                systemImage: "wifi.exclamationmark",
                title: "feat.forum.error.title",
                description: "feat.forum.error.network",
                primaryAction: .init("feat.forum.retry") { await self.viewModel.load() }
            )
            .padding(.top, Spacing.xl)
        }
    }

    private var discussions: some View {
        LazyVStack(alignment: .leading, spacing: Spacing.m) {
            if self.viewModel.isStale {
                self.note(Text("feat.forum.overview.stale"))
            }
            let visible = self.viewModel.visibleDiscussions
            if visible.isEmpty {
                self.emptyState.padding(.top, Spacing.xl)
            }
            ForEach(visible) { discussion in
                Button {
                    self.viewModel.willOpen(discussion)
                    self.onSelect(discussion)
                } label: {
                    ForumDiscussionRow(
                        discussion: discussion,
                        postingsCount: self.viewModel.postingsCount(of: discussion),
                        unreadCount: self.viewModel.unreadCount(of: discussion),
                        courseTitle: self.viewModel.courseTitle(of: discussion)
                    )
                }
                .buttonStyle(.plain)
            }
            if self.viewModel.webOnlyCount > 0 {
                self.note(Text("feat.forum.overview.web_only.courses \(self.viewModel.webOnlyCount)"))
            }
        }
    }

    private func note(_ text: Text) -> some View {
        text
            .font(StudAppFont.footnote)
            .foregroundStyle(StudAppColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var emptyState: StudAppEmptyState {
        switch self.viewModel.emptyReason {
        case .noDiscussions:
            StudAppEmptyState(
                systemImage: "bubble.left.and.bubble.right",
                title: "feat.forum.list.empty.title",
                description: "feat.forum.overview.empty.description"
            )
        case .nothingMine:
            StudAppEmptyState(
                systemImage: "bubble.left.and.bubble.right",
                title: "feat.forum.overview.empty.mine.title",
                description: "feat.forum.overview.empty.mine.description"
            )
        case .nothingSubscribed:
            StudAppEmptyState(
                systemImage: "bell",
                title: "feat.forum.overview.empty.subscribed.title",
                description: "feat.forum.overview.empty.subscribed.description"
            )
        case .noMatch:
            StudAppEmptyState(
                systemImage: "magnifyingglass",
                title: "feat.forum.list.empty.search.title",
                description: "feat.forum.overview.empty.search.description"
            )
        case .allRead:
            StudAppEmptyState(
                systemImage: "checkmark.circle",
                title: "feat.forum.list.empty.read.title",
                description: "feat.forum.overview.empty.read.description"
            )
        case .onlyHidden:
            StudAppEmptyState(
                systemImage: "eye.slash",
                title: "feat.forum.empty.hidden.title",
                description: "feat.forum.empty.hidden.description"
            )
        }
    }
}
