//
//  ParticipantListView.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Lecturer participant roster (read) with CSV export. Presented as a
//  sheet from the Home pinned-course lecturer quick actions.
//

import StudIpCore
import StudIpUI
import SwiftUI
import UniformTypeIdentifiers

struct ParticipantListView: View {
    @State var viewModel: ParticipantListViewModel
    var onClose: () -> Void

    /// Per-person message launcher (lecturer). `nil` hides the envelope affordance
    /// entirely (read-only roster). The host opens the composer.
    var onMessageMember: ((CourseMember) -> Void)?

    @State private var shareURL: URL?
    @State private var exportFailed = false

    var body: some View {
        NavigationStack {
            self.content
                .navigationTitle(Text(verbatim: self.viewModel.courseTitle))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("feat.courses.participants.close") { self.onClose() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            self.shareURL = self.viewModel.csvFileURL()
                            self.exportFailed = self.shareURL == nil
                        } label: {
                            Label("feat.courses.participants.export_csv", systemImage: "square.and.arrow.up")
                        }
                        .disabled(self.csvUnavailable)
                        .accessibilityLabel(Text("feat.courses.participants.export_csv"))
                    }
                }
                .task { await self.viewModel.load() }
                .exportFailureAlert(isPresented: self.$exportFailed)
                .exportShareSheet(item: self.$shareURL, url: \.self) { url in
                    FileShareSheet(
                        url: url,
                        subject: self.viewModel.courseTitle,
                        utType: .commaSeparatedText
                    )
                }
        }
    }

    private var csvUnavailable: Bool {
        if case let .loaded(members) = self.viewModel.state { return members.isEmpty }
        return true
    }

    @ViewBuilder
    private var content: some View {
        switch self.viewModel.state {
        case .loading:
            StudAppLoadingIndicator(
                title: "feat.courses.participants.loading",
                a11yLabel: "feat.courses.participants.loading"
            )
        case let .error(messageKey):
            StudAppErrorState(
                title: "feat.courses.participants.error.title",
                message: LocalizedStringResource(String.LocalizationValue(messageKey)),
                retry: .init("feat.courses.participants.retry") { await self.viewModel.load() }
            )
        case let .loaded(members):
            if members.isEmpty {
                StudAppEmptyState(
                    systemImage: "person.2",
                    title: "feat.courses.participants.empty.title",
                    description: "feat.courses.participants.empty.description"
                )
            } else {
                List(members) { member in
                    HStack(spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: member.name)
                                .font(StudAppFont.body)
                            Text(LocalizedStringKey(member.roleLabelKey))
                                .font(StudAppFont.footnote)
                                .foregroundStyle(StudAppColor.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)

                        if let onMessageMember = self.onMessageMember {
                            Button {
                                onMessageMember(member)
                            } label: {
                                Image(systemName: "envelope")
                                    .font(StudAppFont.body)
                                    .foregroundStyle(.tint)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("feat.courses.participants.message.a11y \(member.name)"))
                        }
                    }
                }
            }
        }
    }
}

/// `URL` is Identifiable via its absolute string so `.sheet(item:)` works.
extension URL: @retroactive Identifiable {
    public var id: String {
        self.absoluteString
    }
}
