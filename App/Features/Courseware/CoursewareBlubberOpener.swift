//
//  CoursewareBlubberOpener.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The `blubber` block jumps into the chat channel when the
//  registry reports `blubber` and the channel is in the local conversation
//  list (which exists only while the chat widget is active).
//  Otherwise the caller falls back to the page in the web.
//

import StudIpCore
import StudIpPlatform
import SwiftUI

@Observable
@MainActor
final class CoursewareBlubberOpener {
    struct Presented: Identifiable {
        let thread: BlubberThread
        let currentUserId: String
        let pollIntervals: BlubberPollIntervals
        let mediaHost: String

        var id: String {
            self.thread.id
        }
    }

    var presented: Presented?
    private let context: CoursewareContext
    private let dependencies: AppDependencies

    init(context: CoursewareContext, dependencies: AppDependencies) {
        self.context = context
        self.dependencies = dependencies
    }

    /// `true` when the channel opened; `false` means "use the web".
    func open(threadId: String) async -> Bool {
        guard self.context.offersBlubber,
              HomeLayoutRepository.shared.visibleSlots().contains(.blubber),
              let session = try? await self.dependencies.sessionStateRepository.loadCurrentSession(),
              let snapshot = session.decodeOrgSnapshot(),
              let thread = try? await self.dependencies.blubberThreadRepository.find(id: threadId, orgId: session.orgId)
        else { return false }
        let profile = try? await self.dependencies.userProfileRepository.find(forOrgId: session.orgId)
        self.presented = Presented(
            thread: thread,
            currentUserId: profile?.id ?? "",
            pollIntervals: BlubberPollIntervals(for: snapshot),
            mediaHost: snapshot.jsonApiBaseUrl.host ?? ""
        )
        return true
    }

    func cover(for presented: Presented) -> some View {
        BlubberChannelCover(
            viewModel: BlubberChannelViewModel(
                thread: presented.thread,
                orgId: self.context.orgId,
                currentUserId: presented.currentUserId,
                pollIntervals: presented.pollIntervals,
                dependencies: self.dependencies
            ),
            media: BlubberMediaContext(loader: self.dependencies.remoteImageLoader, allowedHost: presented.mediaHost),
            dependencies: self.dependencies
        )
    }
}
