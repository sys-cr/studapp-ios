//
//  ForumDiscussionsView.swift
//  App / Features / Forum
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A course's forum discussions as one flat, Discourse-style list.
//
//  Pure presentation around a ``ForumDiscussionsViewModel``. The sub bar
//  carries the search field, the sort menu (activity vs. created) and the
//  "unread only" toggle; the body is a card per thread. When the API denies
//  the read route, the body offers the Stud.IP web forum instead.
//
//  State is never signalled by colour alone: an unread thread carries a
//  brand dot plus its bold count, a sticky thread a pin icon, a closed one
//  a lock with the word.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct ForumDiscussionsView: View {
    @Bindable var viewModel: ForumDiscussionsViewModel

    /// Opens a discussion.
    let onSelect: (ForumDiscussion) -> Void
    /// The course's web forum, for the fallback button. `nil` hides it.
    let webForumURL: URL?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin

    var body: some View {
        StudAppContent(
            title: "feat.forum.list.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courses.detail.description.back.title",
                    a11yLabel: "feat.courses.detail.description.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            subBar: { self.subBar }
        ) {
            self.content
        }
        .task { await self.viewModel.load() }
        .refreshable { await self.viewModel.load() }
        .onReceive(NotificationCenter.default.publisher(for: HiddenAuthorsStore.didChangeNotification)) { _ in
            Task { await self.viewModel.applyHiddenPeople() }
        }
    }

    // MARK: - Sub bar

    private var subBar: some View {
        VStack(spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(StudAppColor.textSecondary)
                TextField("feat.forum.list.search", text: self.$viewModel.searchText)
                    .font(StudAppFont.body)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))

            // Side by side, except where the type is too large for that.
            let layout = self.dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
                : AnyLayout(HStackLayout(spacing: Spacing.s))
            layout {
                Picker("feat.forum.list.sort", selection: self.$viewModel.sort) {
                    Text("feat.forum.list.sort.activity").tag(ForumDiscussionSort.activity)
                    Text("feat.forum.list.sort.created").tag(ForumDiscussionSort.created)
                }
                .pickerStyle(.menu)
                .tint(StudAppColor.accent)

                if self.dynamicTypeSize.isAccessibilitySize == false {
                    Spacer(minLength: Spacing.s)
                }

                Toggle("feat.forum.list.unread_only", isOn: self.$viewModel.onlyUnread)
                    .toggleStyle(.button)
                    .tint(StudAppColor.accent)
                    .font(StudAppFont.footnote)
            }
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
            if self.viewModel.visibleDiscussions.isEmpty {
                self.emptyState.padding(.top, Spacing.xl)
            } else {
                LazyVStack(spacing: Spacing.m) {
                    ForEach(self.viewModel.visibleDiscussions) { discussion in
                        Button {
                            self.onSelect(discussion)
                        } label: {
                            ForumDiscussionRow(
                                discussion: discussion,
                                postingsCount: self.viewModel.postingsCount(of: discussion),
                                unreadCount: self.viewModel.unreadCount(of: discussion)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        case .webFallback:
            self.webFallbackState
        case let .error(message):
            let open = OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)
            StudAppEmptyState(
                systemImage: "wifi.exclamationmark",
                title: "feat.forum.error.title",
                description: LocalizedStringResource(String.LocalizationValue(message)),
                primaryAction: .init("feat.forum.retry") { await self.viewModel.load() },
                secondaryAction: self.webForumURL.map { url in
                    .init("feat.forum.fallback.open_web") { await open(url) }
                }
            )
            .padding(.top, Spacing.xl)
        }
    }

    private var emptyState: StudAppEmptyState {
        switch self.viewModel.emptyReason {
        case .noDiscussions:
            StudAppEmptyState(
                systemImage: "bubble.left.and.bubble.right",
                title: "feat.forum.list.empty.title",
                description: "feat.forum.list.empty.description"
            )
        case .noMatch:
            StudAppEmptyState(
                systemImage: "magnifyingglass",
                title: "feat.forum.list.empty.search.title",
                description: "feat.forum.list.empty.search.description"
            )
        case .allRead:
            StudAppEmptyState(
                systemImage: "checkmark.circle",
                title: "feat.forum.list.empty.read.title",
                description: "feat.forum.list.empty.read.description"
            )
        case .onlyHidden:
            StudAppEmptyState(
                systemImage: "eye.slash",
                title: "feat.forum.empty.hidden.title",
                description: "feat.forum.empty.hidden.description"
            )
        }
    }

    /// Shown when the API does not offer this forum: explain and offer the
    /// Stud.IP web forum. The open action captures a Sendable local, never
    /// the view, so it is safe in the empty state's `@Sendable` action.
    @ViewBuilder private var webFallbackState: some View {
        let open = OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)
        StudAppEmptyState(
            systemImage: "lock.shield",
            title: "feat.forum.fallback.title",
            description: "feat.forum.fallback.description",
            primaryAction: self.webForumURL.map { url in
                .init("feat.forum.fallback.open_web") { await open(url) }
            }
        )
        .padding(.top, Spacing.xl)
    }
}

// MARK: - Row

/// One discussion as a card: type + title, then author, activity and counts.
struct ForumDiscussionRow: View {
    let discussion: ForumDiscussion
    let postingsCount: Int
    let unreadCount: Int
    /// The discussion's course, where the list spans several.
    var courseTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                if self.discussion.isSticky {
                    Label("feat.forum.sticky", systemImage: "pin.fill")
                        .labelStyle(.iconOnly)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.accent)
                        .accessibilityLabel("feat.forum.sticky")
                }
                if let type = self.discussion.discussionType, type.name.isEmpty == false {
                    Text(verbatim: type.name)
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.accentOnSoft)
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, Spacing.xxs)
                        .background(StudAppColor.accentSoft, in: Capsule())
                }
                if self.discussion.isClosed {
                    Label("feat.forum.closed", systemImage: "lock.fill")
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                Spacer(minLength: 0)
                if self.unreadCount > 0 {
                    HStack(spacing: Spacing.xxs) {
                        Circle()
                            .fill(StudAppColor.brand)
                            .frame(width: 8, height: 8)
                        Text(verbatim: "\(self.unreadCount)")
                            .font(StudAppFont.footnote.weight(.semibold))
                            .foregroundStyle(StudAppColor.brand)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("feat.forum.unread.a11y \(self.unreadCount)"))
                }
            }

            if let courseTitle {
                Text(verbatim: courseTitle)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .multilineTextAlignment(.leading)
            }

            Text(verbatim: self.discussion.title)
                .font(StudAppFont.headline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(3)

            HStack(spacing: Spacing.s) {
                if let author = self.discussion.author, author.name.isEmpty == false {
                    Text(verbatim: author.name)
                        .lineLimit(1)
                }
                StudAppRelativeTimestamp(date: self.discussion.sortDate, action: .received)
                    .foregroundStyle(StudAppColor.textSecondary)
                Spacer(minLength: 0)
                Label {
                    Text(verbatim: "\(self.postingsCount)")
                } icon: {
                    Image(systemName: "text.bubble")
                }
                .labelStyle(.titleAndIcon)
                // The name gives way first; a wrapped number reads as two.
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("feat.forum.postings.a11y \(self.postingsCount)"))
            }
            .font(StudAppFont.footnote)
            .foregroundStyle(StudAppColor.textSecondary)
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
    }
}
