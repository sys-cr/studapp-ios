//
// BlubberChannelSearchSheet.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Searching inside one channel. The server answers with matching
// messages; picking one loads the window around it and scrolls there.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct BlubberChannelSearchSheet: View {
    @Bindable var viewModel: BlubberChannelViewModel
    let onClose: () -> Void

    var body: some View {
        StudAppFormSheet(title: "feat.blubber.channel.search", onCancel: self.onClose) {
            VStack(spacing: Spacing.m) {
                StudAppSearchField(
                    text: self.$viewModel.searchText,
                    placeholder: "feat.blubber.channel.search.placeholder",
                    clearA11yLabel: "feat.blubber.channel.search.clear"
                )
                .padding(.horizontal, Spacing.l)

                if self.viewModel.searchFailed {
                    BlubberSearchErrorState { @Sendable in await self.viewModel.search() }
                } else if let results = self.viewModel.searchResults {
                    if results.isEmpty {
                        StudAppEmptyState(
                            systemImage: "magnifyingglass",
                            title: "feat.blubber.channel.search.empty.title",
                            description: "feat.blubber.channel.search.empty.description"
                        )
                    } else {
                        self.list(results)
                    }
                } else {
                    Text("feat.blubber.channel.search.hint")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .padding(.horizontal, Spacing.l)
                    Spacer()
                }
            }
            .padding(.top, Spacing.m)
        }
        .task(id: self.viewModel.searchText) { await self.viewModel.search() }
    }

    private func list(_ results: [BlubberComment]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(results) { comment in
                    Button {
                        self.onClose()
                        Task { await self.viewModel.jump(to: comment) }
                    } label: {
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            HStack {
                                Text(comment.authorName ?? "")
                                    .font(StudAppFont.caption.weight(.semibold))
                                    .foregroundStyle(StudAppColor.textSecondary)
                                Spacer(minLength: Spacing.s)
                                Text(comment.mkdate, style: .date)
                                    .font(StudAppFont.caption)
                                    .foregroundStyle(StudAppColor.textSecondary)
                            }
                            Text(comment.bodyPlain)
                                .font(StudAppFont.subheadline)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, Spacing.s)
                        .padding(.horizontal, Spacing.l)
                        .frame(minHeight: HitTarget.minimum)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("feat.blubber.channel.search.jump.a11y_hint")
                    Divider().padding(.leading, Spacing.l)
                }
            }
        }
    }
}

/// Takes the place of the results when a search got no answer.
struct BlubberSearchErrorState: View {
    let retry: @Sendable () async -> Void

    var body: some View {
        StudAppErrorState(
            title: "feat.blubber.search.error.title",
            message: "feat.blubber.list.error.message",
            retry: .init("feat.blubber.list.error.retry") { await self.retry() }
        )
    }
}
