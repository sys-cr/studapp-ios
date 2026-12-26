//
//  CourseParticipantsSection.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Expandable participant roster embedded in CourseDetail, shown ONLY to
//  lecturers (dozent/tutor) of the course. Each row offers a "message"
//  action; a header action sends a round-mail to everyone.
//  Thin, previewable component; the per-course role gate, data load and
//  composer wiring live in ``CourseParticipantsSectionHost``.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Render state for ``CourseParticipantsSection``.
enum ParticipantsSectionState: Equatable {
    case loading
    case loaded([CourseMember])
    case empty
    case error
}

/// Lecturer-only, collapsible participant roster card for CourseDetail.
struct CourseParticipantsSection: View {
    let state: ParticipantsSectionState

    var onMessageMember: (CourseMember) -> Void = { _ in }
    var onMessageAll: () -> Void = {}
    /// Loads the roster again after it failed.
    var onRetry: () async -> Void = {}

    @State private var isExpanded: Bool

    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion

    init(
        state: ParticipantsSectionState,
        initiallyExpanded: Bool = false,
        onMessageMember: @escaping (CourseMember) -> Void = { _ in },
        onMessageAll: @escaping () -> Void = {},
        onRetry: @escaping () async -> Void = {}
    ) {
        self.state = state
        self.onMessageMember = onMessageMember
        self.onMessageAll = onMessageAll
        self.onRetry = onRetry
        self._isExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            self.header
            if self.isExpanded {
                Divider().opacity(0.4)
                self.expandedContent
            }
        }
        .padding(.vertical, Spacing.m)
        .padding(.horizontal, Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studAppMaterialBackground(
            .ultraThin,
            in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .animation(self.reduceMotion ? nil : .snappy(duration: 0.2), value: self.isExpanded)
    }

    // MARK: - Header

    private var header: some View {
        Button {
            self.isExpanded.toggle()
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "person.2.fill")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: Spacing.xs) {
                        Text("feat.courses.participants.section.title")
                            .font(StudAppFont.headline)
                        if case let .loaded(members) = state {
                            Text(verbatim: "(\(members.count))")
                                .font(StudAppFont.subheadline)
                                .foregroundStyle(StudAppColor.textSecondary)
                        }
                    }
                    Text("feat.courses.participants.section.lecturer_only")
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                Spacer(minLength: Spacing.s)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(StudAppColor.textSecondary)
                    .rotationEffect(.degrees(self.isExpanded ? 0 : -90))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text(self.isExpanded
                ? "feat.courses.participants.section.collapse_hint"
                : "feat.courses.participants.section.expand_hint"))
    }

    // MARK: - Expanded content

    @ViewBuilder
    private var expandedContent: some View {
        switch self.state {
        case .loading:
            StudAppLoadingIndicator(
                title: "feat.courses.participants.loading",
                a11yLabel: "feat.courses.participants.loading"
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.m)

        case .empty:
            Text("feat.courses.participants.empty.description")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Spacing.xs)

        case .error:
            Text("feat.courses.participants.error.message")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Spacing.xs)
            Button("feat.courses.participants.retry") { Task { await self.onRetry() } }
                .font(StudAppFont.subheadline.weight(.medium))
                .frame(minHeight: HitTarget.minimum)

        case let .loaded(members):
            self.messageAllButton
            VStack(spacing: Spacing.xs) {
                ForEach(members) { member in
                    self.memberRow(member)
                }
            }
        }
    }

    private var messageAllButton: some View {
        Button {
            self.onMessageAll()
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "megaphone.fill")
                Text("feat.courses.participants.message_all")
                    .font(StudAppFont.subheadline.weight(.medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.tint)
            .padding(.vertical, Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("feat.courses.participants.message_all"))
    }

    private func memberRow(_ member: CourseMember) -> some View {
        HStack(spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: member.name)
                    .font(StudAppFont.body)
                Text(LocalizedStringKey(member.roleLabelKey))
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Combine only name+role; the button must stay a separate,
            // focusable element so VoiceOver can activate it.
            .accessibilityElement(children: .combine)

            Button {
                self.onMessageMember(member)
            } label: {
                Image(systemName: "envelope")
                    .foregroundStyle(.tint)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("feat.courses.participants.message.a11y \(member.name)"))
        }
        .padding(.vertical, Spacing.xxs)
    }
}

// MARK: - Previews

private let sampleMembers: [CourseMember] = [
    CourseMember(id: "u1", name: "Prof. Dr. Ada Lovelace", permission: "dozent"),
    CourseMember(id: "u2", name: "Alan Turing", permission: "tutor"),
    CourseMember(id: "u3", name: "Grace Hopper", permission: "autor"),
    CourseMember(id: "u4", name: "Katherine Johnson", permission: "user"),
    CourseMember(id: "u5", name: "Donald E. Knuth", permission: "user")
]

#Preview("loaded · collapsed") {
    CourseParticipantsSection(state: .loaded(sampleMembers))
        .padding()
}

#Preview("loaded · expanded") {
    ExpandedPreview(state: .loaded(sampleMembers))
}

#Preview("loading") { ExpandedPreview(state: .loading) }
#Preview("empty") { ExpandedPreview(state: .empty) }
#Preview("error") { ExpandedPreview(state: .error) }

#Preview("dark") {
    ExpandedPreview(state: .loaded(sampleMembers))
        .preferredColorScheme(.dark)
}

#Preview("dynamicType XXL") {
    ExpandedPreview(state: .loaded(sampleMembers))
        .environment(\.dynamicTypeSize, .accessibility3)
}

/// Helper that seeds the section already expanded for the state previews.
private struct ExpandedPreview: View {
    let state: ParticipantsSectionState
    var body: some View {
        CourseParticipantsSection(state: self.state, initiallyExpanded: true)
            .padding()
    }
}
