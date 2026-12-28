//
// BlubberListView.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Conversation list grouped by kind; every channel is a card.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct BlubberListView: View {
    let state: BlubberListViewModel.State
    let onSelect: (BlubberThread) -> Void
    let onRetry: @Sendable () async -> Void
    /// Server hits while a search is running; `nil` shows the grouped list.
    var searchResults: [BlubberListViewModel.Item]?
    /// Set when the search got no answer.
    var onRetrySearch: (@Sendable () async -> Void)?

    var body: some View {
        if let onRetrySearch {
            BlubberSearchErrorState { await onRetrySearch() }
        } else if let searchResults {
            self.searchList(searchResults)
        } else {
            self.groupedList
        }
    }

    @ViewBuilder private func searchList(_ items: [BlubberListViewModel.Item]) -> some View {
        if items.isEmpty {
            StudAppEmptyState(
                systemImage: "magnifyingglass",
                title: "feat.blubber.list.search.empty.title",
                description: "feat.blubber.list.search.empty.description"
            )
        } else {
            ScrollView {
                LazyVStack(spacing: Spacing.s) {
                    ForEach(items) { item in
                        Button { self.onSelect(item.thread) } label: { self.row(item) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.bottom, Spacing.xl)
            }
            .background(StudAppColor.background)
        }
    }

    @ViewBuilder private var groupedList: some View {
        switch self.state {
        case .loading:
            StudAppLoadingIndicator(title: "feat.blubber.list.loading", a11yLabel: "feat.blubber.list.loading")
        case let .loaded(sections):
            if sections.isEmpty {
                StudAppEmptyState(
                    systemImage: "bubble.left.and.bubble.right",
                    title: "feat.blubber.list.empty.title",
                    description: "feat.blubber.list.empty.description"
                )
            } else {
                self.list(sections)
            }
        case .error:
            StudAppErrorState(
                title: "feat.blubber.list.error.title",
                message: "feat.blubber.list.error.message",
                retry: .init("feat.blubber.list.error.retry") { await self.onRetry() }
            )
        }
    }

    private func list(_ sections: [BlubberListViewModel.Section]) -> some View {
        ScrollView {
            LazyVStack(spacing: Spacing.s) {
                ForEach(sections) { section in
                    BlubberChannelSectionHeader(
                        kind: section.contextType.kind,
                        title: section.contextType.sectionTitle,
                        note: section.contextType.sectionNote
                    )
                    ForEach(section.items) { item in
                        Button {
                            self.onSelect(item.thread)
                        } label: {
                            self.row(item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("blubber.channel.row.\(item.thread.id)")
                    }
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.bottom, Spacing.xl)
        }
        .background(StudAppColor.background)
        .accessibilityIdentifier("blubber.channel.list")
    }

    private func row(_ item: BlubberListViewModel.Item) -> some View {
        let type = item.thread.contextType
        return BlubberChannelRow(
            name: item.thread.name,
            kind: type.kind,
            kindLabel: type.kindLabel,
            detailText: Self.detailText(item),
            previewText: item.previewText,
            lastActivity: item.thread.latestActivity,
            unreadCount: item.unreadCount,
            unreadA11yText: BlubberPresentation.unreadText(item.unreadCount),
            tint: Self.courseTint(item)
        )
    }

    /// Second line of a card: the read-only hint, or – for the one
    /// institution-wide stream – what makes it different from the other
    /// public channels.
    private static func detailText(_ item: BlubberListViewModel.Item) -> String? {
        if item.thread.isCommentable == false { return String(localized: "feat.blubber.list.read_only") }
        guard item.thread.id == BlubberThread.globalStreamId else { return nil }
        return String(localized: "feat.blubber.list.global_stream")
    }

    /// Course channels carry the course colour used across the app: the
    /// user-assigned group, otherwise the deterministic course-ID colour.
    private static func courseTint(_ item: BlubberListViewModel.Item) -> Color? {
        guard item.thread.contextType == .course, let courseId = item.thread.contextId else { return nil }
        if let group = item.courseColorGroup { return StudAppColor.courseGroupColor(group) }
        return StudAppColor.color(forCourseID: courseId)
    }
}
