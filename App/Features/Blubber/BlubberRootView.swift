//
// BlubberRootView.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Full-screen host of the chats: conversation list with its own
// navigation stack, channel as push destination, help sheet.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct BlubberRootView: View {
    let dependencies: AppDependencies
    let orgId: String
    let currentUserId: String
    let pollIntervals: BlubberPollIntervals
    let mediaHost: String

    @Environment(\.dismiss) private var dismiss
    @State private var listViewModel: BlubberListViewModel?
    @State private var selectedThread: BlubberThread?
    /// Counts come from the local store, so closing a channel updates them at once.
    private var isChannelOpen: Bool {
        self.selectedThread != nil
    }

    @State private var showsHelp = false
    @State private var showingNewChat = false

    var body: some View {
        NavigationStack {
            Group {
                if let listViewModel {
                    VStack(spacing: 0) {
                        StudAppSearchField(
                            text: Bindable(listViewModel).searchText,
                            placeholder: "feat.blubber.list.search",
                            clearA11yLabel: "feat.blubber.list.search.clear"
                        )
                        .padding(.horizontal, Spacing.l)
                        .padding(.bottom, Spacing.s)

                        BlubberListView(
                            state: listViewModel.state,
                            onSelect: { self.selectedThread = $0 },
                            onRetry: { @Sendable in await listViewModel.refresh() },
                            searchResults: listViewModel.searchResults,
                            onRetrySearch: listViewModel.searchFailed
                                ? { @Sendable in await listViewModel.search() } : nil
                        )
                        .refreshable { await listViewModel.refresh() }
                    }
                    .task(id: listViewModel.searchText) { await listViewModel.search() }
                }
            }
            .studAppUnifiedNavBar(
                title: "feat.blubber.list.title",
                leading: {
                    StudAppBackButton(
                        title: "feat.blubber.nav.close",
                        a11yLabel: "feat.blubber.nav.close.a11y",
                        action: { self.dismiss() }
                    )
                },
                trailing: {
                    // Icon-only buttons are the size of their glyph unless
                    // they are told otherwise – both carry the full
                    // 44 pt target so they stay reachable.
                    HStack(spacing: Spacing.s) {
                        Button {
                            self.showingNewChat = true
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("feat.blubber.new_chat.title")

                        Button {
                            self.showsHelp = true
                        } label: {
                            Image(systemName: "questionmark.circle")
                                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("help.menu.title")
                    }
                }
            )
            .navigationDestination(item: self.$selectedThread) { thread in
                BlubberChannelView(
                    viewModel: BlubberChannelViewModel(
                        thread: thread,
                        orgId: self.orgId,
                        currentUserId: self.currentUserId,
                        pollIntervals: self.pollIntervals,
                        dependencies: self.dependencies
                    ),
                    media: BlubberMediaContext(
                        loader: self.dependencies.remoteImageLoader,
                        allowedHost: self.mediaHost
                    ),
                    dependencies: self.dependencies
                )
            }
        }
        // While a channel is open the list is behind it: it polls for
        // nothing anyone can see, and the channel polls for itself. On the
        // way back the list re-reads the store, so the unread counts are
        // right the moment it appears.
        .onChange(of: self.isChannelOpen) { _, isOpen in
            guard let listViewModel else { return }
            if isOpen {
                listViewModel.stop()
            } else {
                Task { await listViewModel.resume() }
            }
        }
        .sheet(isPresented: self.$showingNewChat) {
            BlubberNewChatSheet(
                dependencies: self.dependencies,
                orgId: self.orgId,
                onCreated: { thread in
                    self.showingNewChat = false
                    Task { await self.listViewModel?.refresh() }
                    self.selectedThread = thread
                },
                onClose: { self.showingNewChat = false }
            )
        }
        .helpSheet(topic: .blubber, isPresented: self.$showsHelp)
        .task {
            let viewModel = BlubberListViewModel(
                orgId: self.orgId,
                currentUserId: self.currentUserId,
                pollIntervals: self.pollIntervals,
                dependencies: self.dependencies
            )
            self.listViewModel = viewModel
            await viewModel.start()
        }
        .onDisappear { self.listViewModel?.stop() }
    }
}
