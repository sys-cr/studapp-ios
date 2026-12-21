//
// BlubberCourseCard.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Course-detail card for the course's Blubber channel. It shows only when
// the chat widget is active and the synchronised conversation list holds
// a channel for this course – the list is the truth, there is no probe.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct BlubberCourseCard: View {
    let courseId: String
    let dependencies: AppDependencies

    @State private var model = BlubberCourseCardModel()
    @State private var showingChannel = false

    var body: some View {
        if let thread = self.model.thread, let context = self.model.context {
            Button { self.showingChannel = true } label: {
                StudAppTargetTile(
                    title: "feat.blubber.course_card.title",
                    detail: self.detail(thread),
                    symbol: .studApp(.blubber),
                    marker: self.model.unreadCount > 0
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint("feat.blubber.course_card.a11y_hint")
            .accessibilityIdentifier("course.detail.widget.blubber")
            .fullScreenCover(
                isPresented: self.$showingChannel,
                onDismiss: { Task { await self.model.reload() } },
                content: { self.channelCover(thread, context: context) }
            )
        } else {
            Color.clear.frame(height: 0)
                .task { await self.model.load(courseId: self.courseId, dependencies: self.dependencies) }
        }
    }

    private func channelCover(_ thread: BlubberThread, context: BlubberCourseCardModel.Context) -> some View {
        BlubberChannelCover(
            viewModel: BlubberChannelViewModel(
                thread: thread,
                orgId: context.orgId,
                currentUserId: context.currentUserId,
                pollIntervals: context.pollIntervals,
                dependencies: self.dependencies
            ),
            media: BlubberMediaContext(loader: self.dependencies.remoteImageLoader, allowedHost: context.mediaHost),
            dependencies: self.dependencies
        )
    }

    /// New posts, or a note that the channel is still empty.
    private func detail(_ thread: BlubberThread) -> LocalizedStringKey? {
        if self.model.unreadCount > 0 {
            return "feat.blubber.course_card.unread \(self.model.unreadCount)"
        }
        return thread.latestActivity == nil ? "feat.blubber.course_card.no_activity" : nil
    }
}

struct BlubberChannelCover: View {
    @State var viewModel: BlubberChannelViewModel
    let media: BlubberMediaContext
    let dependencies: AppDependencies
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BlubberChannelView(viewModel: self.viewModel, media: self.media, dependencies: self.dependencies)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("feat.blubber.nav.close") { self.dismiss() }
                    }
                }
        }
    }
}

/// Resolves the course channel from the local list; syncs the list once
/// when nothing is stored yet.
@Observable
@MainActor
final class BlubberCourseCardModel {
    struct Context {
        let orgId: String
        let currentUserId: String
        let pollIntervals: BlubberPollIntervals
        let mediaHost: String
    }

    private(set) var thread: BlubberThread?
    private(set) var context: Context?
    private(set) var unreadCount = 0
    private var courseId = ""
    private var dependencies: AppDependencies?

    func load(courseId: String, dependencies: AppDependencies) async {
        self.courseId = courseId
        self.dependencies = dependencies
        guard HomeLayoutRepository.shared.visibleSlots().contains(.blubber) else { return }
        guard
            let session = try? await dependencies.sessionStateRepository.loadCurrentSession(),
            let snapshot = session.decodeOrgSnapshot(),
            BlubberCapability.isEnabled(for: snapshot)
        else { return }
        let profile = try? await dependencies.userProfileRepository.find(forOrgId: session.orgId)
        self.context = Context(
            orgId: session.orgId,
            currentUserId: profile?.id ?? "",
            pollIntervals: BlubberPollIntervals(for: snapshot),
            mediaHost: snapshot.jsonApiBaseUrl.host ?? ""
        )
        await self.reload()
        if self.thread == nil {
            await dependencies.blubberSyncService.syncList(orgId: session.orgId, full: false)
            await self.reload()
        }
    }

    func reload() async {
        guard let dependencies, let context else { return }
        let repository = dependencies.blubberThreadRepository
        self.thread = try? await repository.thread(forCourseId: self.courseId, orgId: context.orgId)
        guard let thread else { return }
        self.unreadCount = await dependencies.blubberSyncService.unreadCount(
            threadId: thread.id,
            orgId: context.orgId,
            currentUserId: context.currentUserId,
            hiddenAuthorIds: HiddenAuthorsStore.hiddenIds(forOrgId: context.orgId).subtracting([context.currentUserId])
        )
    }
}
