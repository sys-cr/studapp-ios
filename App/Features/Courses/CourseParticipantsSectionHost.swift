//
//  CourseParticipantsSectionHost.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Host for the lecturer-only participant section in CourseDetail. Renders
//  the state of ``ParticipantsSectionViewModel`` and presents its composers,
//  so ``CourseParticipantsSection`` stays a thin, previewable view. Injected
//  into ``CourseDetailView`` as an `AnyView`.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct CourseParticipantsSectionHost: View {
    @State private var viewModel: ParticipantsSectionViewModel
    private let initiallyExpanded: Bool

    init(dependencies: AppDependencies, courseId: String, initiallyExpanded: Bool = false) {
        self.initiallyExpanded = initiallyExpanded
        self._viewModel = State(initialValue: ParticipantsSectionViewModel(
            courseId: courseId,
            dependencies: dependencies
        ))
    }

    var body: some View {
        // An always-present zero-height anchor keeps the view in the layout
        // so `.task` reliably fires (an empty conditional view may never
        // "appear").
        VStack(spacing: 0) {
            if self.viewModel.showsSection {
                CourseParticipantsSection(
                    state: self.viewModel.sectionState,
                    initiallyExpanded: self.initiallyExpanded,
                    onMessageMember: self.viewModel.messageMember,
                    onMessageAll: self.viewModel.messageAll,
                    onRetry: self.viewModel.load
                )
            } else if let failureKey = self.viewModel.failureKey {
                StudAppErrorState(
                    title: "feat.courses.participants.error.title",
                    message: LocalizedStringResource(String.LocalizationValue(failureKey)),
                    retry: .init("feat.courses.participants.retry") { await self.viewModel.load() }
                )
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task { await self.viewModel.load() }
        .sheet(item: self.$viewModel.contactComposer) { vm in
            MessageComposerView(viewModel: vm, onClose: { self.viewModel.contactComposer = nil })
        }
        .sheet(item: self.$viewModel.massMailComposer) { vm in
            LecturerComposerView(viewModel: vm, onClose: { self.viewModel.massMailComposer = nil })
        }
    }
}
