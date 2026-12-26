//
// BlubberChannelView.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The channel: timeline anchored at the bottom, unread divider, gap rows
// that load history, composer with outbox states.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct BlubberChannelView: View {
    @State var viewModel: BlubberChannelViewModel
    let media: BlubberMediaContext
    let dependencies: AppDependencies

    @Environment(\.dismiss) private var dismiss
    @State private var didSettlePosition = false
    @State private var commentToDelete: BlubberComment?
    @State private var showingSearch = false
    @State private var showingParticipants = false
    @State private var authorToHide: BlubberComment?
    @State private var report: ContentReportRequest?

    var body: some View {
        Group {
            if self.viewModel.isUnavailable {
                StudAppEmptyState(
                    systemImage: "bubble.left.and.exclamationmark.bubble.right",
                    title: "feat.blubber.channel.unavailable.title",
                    description: "feat.blubber.channel.unavailable.description"
                )
            } else if self.viewModel.rows.isEmpty, self.viewModel.hasLoadedOnce {
                StudAppEmptyState(
                    systemImage: "bubble.left.and.bubble.right",
                    title: "feat.blubber.channel.empty.title",
                    description: "feat.blubber.channel.empty.description"
                )
            } else {
                self.timeline
            }
        }
        .safeAreaInset(edge: .bottom) {
            if self.viewModel.canSend, self.viewModel.isUnavailable == false {
                VStack(spacing: 0) {
                    if self.viewModel.thread.contextType == .public { self.publicBanner }
                    if self.viewModel.editingComment != nil { self.editingBanner }
                    BlubberComposer(
                        text: self.$viewModel.draft,
                        placeholder: "feat.blubber.composer.placeholder",
                        sendTitle: self.viewModel.editingComment == nil
                            ? "feat.blubber.composer.send" : "feat.blubber.composer.save"
                    ) {
                        Task { await self.viewModel.send() }
                    }
                }
            }
        }
        .confirmationDialog(
            "feat.blubber.channel.delete.title",
            isPresented: Binding(
                get: { self.commentToDelete != nil },
                set: { if $0 == false { self.commentToDelete = nil } }
            ),
            titleVisibility: .visible,
            actions: {
                Button("feat.blubber.channel.delete.confirm", role: .destructive) {
                    guard let comment = self.commentToDelete else { return }
                    self.commentToDelete = nil
                    Task { await self.viewModel.delete(comment) }
                }
                Button("common.cancel", role: .cancel) { self.commentToDelete = nil }
            }
        )
        .confirmationDialog(
            "feat.moderation.hide.title",
            isPresented: Binding(
                get: { self.authorToHide != nil },
                set: { if $0 == false { self.authorToHide = nil } }
            ),
            titleVisibility: .visible,
            actions: {
                Button("feat.moderation.hide.confirm") {
                    guard let comment = self.authorToHide else { return }
                    self.authorToHide = nil
                    Task { await self.viewModel.hideAuthor(of: comment) }
                }
                Button("common.cancel", role: .cancel) { self.authorToHide = nil }
            },
            message: { Text("feat.moderation.hide.message") }
        )
        .contentReportMail(self.$report)
        .alert(
            Text(LocalizedStringKey(self.viewModel.failure?.titleKey ?? "")),
            isPresented: Binding(
                get: { self.viewModel.failure != nil },
                set: { if $0 == false { self.viewModel.failure = nil } }
            ),
            presenting: self.viewModel.failure
        ) { _ in
            Button("common.ok", role: .cancel) {}
        } message: { failure in
            Text(LocalizedStringKey(failure.messageKey))
        }
        .studAppPushedNavBar(
            verbatimTitle: self.viewModel.thread.name,
            backTitle: "feat.blubber.list.title",
            trailing: { self.channelMenu }
        )
        .sheet(isPresented: self.$showingSearch) {
            BlubberChannelSearchSheet(
                viewModel: self.viewModel,
                onClose: { self.showingSearch = false }
            )
        }
        .sheet(isPresented: self.$showingParticipants) {
            BlubberParticipantsSheet(
                dependencies: self.dependencies,
                threadId: self.viewModel.thread.id,
                orgId: self.viewModel.orgIdForDisplay,
                currentUserId: self.viewModel.currentUserIdForDisplay,
                onLeft: {
                    self.showingParticipants = false
                    self.dismiss()
                },
                onClose: { self.showingParticipants = false }
            )
        }
        .background(StudAppColor.background)
        .task { await self.viewModel.open() }
        .onDisappear { self.viewModel.close() }
    }

    private var timeline: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: Spacing.m) {
                    if self.viewModel.historyExhausted == false, self.viewModel.hasLoadedOnce {
                        self.loadOlderRow
                    }
                    ForEach(self.viewModel.rows) { row in
                        self.view(for: row).id(row.id)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.m)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: self.viewModel.scrollTarget) { _, target in
                guard let target else { return }
                withAnimation { proxy.scrollTo(target, anchor: .center) }
                self.viewModel.consumeScrollTarget()
            }
            // The stored messages are on screen before the server answers: jump
            // as soon as there is something unread, once, and never after the
            // first load, when the person may be reading.
            .onChange(of: self.dividerState, initial: true) { _, state in
                guard self.didSettlePosition == false else { return }
                if state.hasDivider { proxy.scrollTo("unread", anchor: .top) }
                self.didSettlePosition = state.hasDivider || state.hasLoaded
            }
        }
        .accessibilityIdentifier("blubber.timeline")
    }

    /// Channel actions: search, participants (private chats), notifications.
    private var channelMenu: some View {
        Menu {
            Button("feat.blubber.channel.search", systemImage: "magnifyingglass") { self.showingSearch = true }
            if self.viewModel.thread.contextType == .private {
                Button("feat.blubber.participants.title", systemImage: "person.2") { self.showingParticipants = true }
            }
            Button {
                Task { await self.viewModel.toggleFollow() }
            } label: {
                Label(
                    self.viewModel.isFollowed ? "feat.blubber.channel.unfollow" : "feat.blubber.channel.follow",
                    systemImage: self.viewModel.isFollowed ? "bell.slash" : "bell"
                )
            }
            if let request = self.viewModel.threadReportRequest {
                Button("feat.blubber.channel.report", systemImage: "exclamationmark.bubble") { self.report = request }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("feat.blubber.channel.menu.a11y")
    }

    private struct DividerState: Equatable {
        let hasDivider: Bool
        let hasLoaded: Bool
    }

    private var dividerState: DividerState {
        DividerState(
            hasDivider: self.viewModel.rows.contains(where: Self.isUnreadDivider),
            hasLoaded: self.viewModel.hasLoadedOnce
        )
    }

    private nonisolated static func isUnreadDivider(_ row: BlubberTimelineRow) -> Bool {
        if case .unreadDivider = row { return true }
        return false
    }

    /// Shown above the composer in a public channel: what you write here
    /// is readable by everyone at the institution, not just by the person
    /// whose name is in the title.
    private var publicBanner: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "globe").accessibilityHidden(true)
            Text("feat.blubber.channel.public_notice")
                .font(StudAppFont.footnote)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.xs)
        .background(StudAppColor.backgroundSecondary)
        .accessibilityElement(children: .combine)
    }

    /// Shown above the composer while an own message is being edited.
    private var editingBanner: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "pencil").accessibilityHidden(true)
            Text("feat.blubber.channel.editing")
                .font(StudAppFont.footnote.weight(.semibold))
            Spacer(minLength: 0)
            Button("feat.blubber.channel.editing.cancel") { self.viewModel.cancelEdit() }
                .font(StudAppFont.footnote)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.xs)
        .background(StudAppColor.accentSoft)
        .accessibilityElement(children: .contain)
    }

    private var loadOlderRow: some View {
        BlubberGapRow(
            title: "feat.blubber.channel.load_older",
            periodText: "",
            isLoading: self.viewModel.isLoadingOlder
        ) {
            Task { await self.viewModel.loadOlder() }
        }
    }

    @ViewBuilder
    private func view(for row: BlubberTimelineRow) -> some View {
        switch row {
        case let .gap(range):
            BlubberGapRow(
                title: "feat.blubber.channel.load_older",
                periodText: BlubberPresentation.periodText(range),
                isLoading: self.viewModel.isLoadingOlder
            ) {
                Task { await self.viewModel.fillGap(range) }
            }
        case let .unreadDivider(count):
            BlubberUnreadDivider(text: BlubberPresentation.dividerText(count))
        case let .comment(comment):
            self.bubble(comment)
        case let .outbox(item):
            self.outboxBubble(item)
        }
    }

    private func bubble(_ comment: BlubberComment) -> some View {
        let isOwn = comment.authorId == self.viewModel.currentUserIdForDisplay
        let rendered = self.viewModel.rendered(comment)
        let isForeign = self.viewModel.isForeign(comment)
        let reportRequest = isForeign ? self.viewModel.reportRequest(for: comment) : nil
        return BlubberMessageBubble(
            authorName: comment.authorName,
            body: rendered.body,
            timestamp: comment.mkdate,
            isOwn: isOwn,
            onEdit: comment.isWritable ? { self.viewModel.beginEdit(comment) } : nil,
            onDelete: comment.isWritable ? { self.commentToDelete = comment } : nil,
            onReport: reportRequest.map { request in { self.report = request } },
            onHideAuthor: isForeign ? { self.authorToHide = comment } : nil,
            avatar: isOwn ? nil : AnyView(
                BlubberRemoteAvatar(name: comment.authorName, url: comment.authorAvatarURL, context: self.media)
            ),
            media: rendered.images.isEmpty
                ? nil : AnyView(BlubberRemoteImages(urls: rendered.images, context: self.media))
        )
        .onAppear {
            if self.viewModel.rows.last?.id == "c-\(comment.id)" {
                Task { await self.viewModel.reachedEnd() }
            }
        }
    }

    private func outboxBubble(_ item: BlubberOutboxItem) -> some View {
        let state: BlubberSendState = switch item.state {
        case .failed: .failed
        case .pending where item.attempt > 0: .waiting
        case .pending, .sending: .sending
        }
        return BlubberMessageBubble(
            authorName: nil,
            body: AttributedString(item.content),
            timestamp: item.createdAt,
            isOwn: true,
            sendState: state,
            onRetry: { Task { await self.viewModel.retry(item) } },
            onDiscard: { Task { await self.viewModel.discard(item) } }
        )
    }
}
