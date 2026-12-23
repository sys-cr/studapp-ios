//
//  CoursewareUnitListView.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The readable units of a course, sorted by `position`: the root page's
//  title, its description as plain text, and the note that sequential
//  progress is only recorded in the browser. The list comes from the
//  session memory the card filled, so opening it costs no request.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Loads the units and pushes the reader.
struct CoursewareUnitListScreen: View {
    let context: CoursewareContext
    let dependencies: AppDependencies

    @State private var state: CoursewareUnitListState = .loading
    @State private var selected: CoursewareUnit?

    var body: some View {
        CoursewareUnitListView(
            state: self.state,
            onSelect: { self.selected = $0 },
            onRetry: { await self.load(force: true) }
        )
        .task { await self.load(force: false) }
        .navigationDestination(item: self.$selected) { unit in
            CoursewareReaderScreen(context: self.context, unit: unit, dependencies: self.dependencies)
        }
    }

    private func load(force: Bool) async {
        do {
            let client = try await self.dependencies.jsonApiClientFactory.make(forOrgId: self.context.orgId)
            let loaded = try await self.dependencies.coursewareStore.units(
                courseId: self.context.courseId, orgId: self.context.orgId, client: client, forceRefresh: force
            )
            self.state = .loaded(loaded.value, isStale: loaded.isStale)
        } catch is CancellationError {
            return
        } catch {
            self.state = .failed(CoursewareFailure.classify(error))
        }
    }
}

enum CoursewareUnitListState: Equatable {
    case loading
    case loaded([CoursewareUnit], isStale: Bool)
    case failed(CoursewareFailure)
}

/// Plain-state list, also used by the reference renders.
struct CoursewareUnitListView: View {
    let state: CoursewareUnitListState
    let onSelect: (CoursewareUnit) -> Void
    let onRetry: @Sendable () async -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StudAppContent(
            title: "feat.courseware.card.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courseware.units.back.title",
                    a11yLabel: "feat.courseware.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            content: { self.content }
        )
    }

    @ViewBuilder private var content: some View {
        Text("feat.courseware.units.title")
            .font(StudAppFont.title2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
        switch self.state {
        case .loading:
            StudAppLoadingIndicator(
                title: "feat.courseware.loading.message",
                a11yLabel: "feat.courseware.loading.a11y_label"
            )
        case let .loaded(units, isStale):
            if isStale { CoursewareStaleBanner() }
            if units.isEmpty {
                StudAppEmptyState(
                    systemImage: "book.closed",
                    title: "feat.courseware.units.empty.title",
                    description: "feat.courseware.units.empty.description"
                )
            } else {
                VStack(spacing: Spacing.m) {
                    ForEach(units) { self.row($0) }
                }
            }
        case let .failed(failure):
            CoursewareErrorView(failure: failure, retry: { await self.onRetry() })
        }
    }

    @ViewBuilder
    private func row(_ unit: CoursewareUnit) -> some View {
        if unit.rootCanVisit {
            Button { self.onSelect(unit) } label: { CoursewareUnitRow(unit: unit) }
                .buttonStyle(.plain)
                .accessibilityHint(Text("feat.courseware.units.row.a11y_hint"))
                .accessibilityIdentifier("courseware.unit.\(unit.id)")
        } else {
            CoursewareUnitRow(unit: unit)
        }
    }
}

private struct CoursewareUnitRow: View {
    let unit: CoursewareUnit
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            // At accessibility sizes the text needs the width more than the symbol.
            if self.typeSize.isAccessibilitySize == false {
                StudAppIconTile(.studApp(.courseware))
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: self.unit.title)
                    .font(StudAppFont.headline)
                    .foregroundStyle(.primary)
                if self.unit.description.isEmpty == false {
                    Text(verbatim: self.unit.description)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(4)
                }
                if self.unit.rootCanVisit == false {
                    CoursewareLockLabel()
                }
                if self.unit.isSequential {
                    Label("feat.courseware.sequential.note", systemImage: "info.circle")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if self.unit.rootCanVisit {
                Image(systemName: "chevron.right")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studAppAuroraRim()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// "Not released yet" with a lock; VoiceOver hears the words, not the icon.
struct CoursewareLockLabel: View {
    var body: some View {
        Label {
            Text("feat.courseware.locked")
        } icon: {
            Image(systemName: "lock.fill").accessibilityHidden(true)
        }
        .font(StudAppFont.footnote.weight(.semibold))
        .foregroundStyle(StudAppColor.textSecondary)
    }
}

/// "Outdated" note over content from the session memory.
struct CoursewareStaleBanner: View {
    var body: some View {
        Label {
            Text("feat.courseware.stale")
        } icon: {
            Image(systemName: "clock.arrow.circlepath").accessibilityHidden(true)
        }
        .font(StudAppFont.footnote.weight(.semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            StudAppColor.backgroundSecondary,
            in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("courseware.stale")
    }
}

/// Error with retry; the text follows the failure class.
struct CoursewareErrorView: View {
    let failure: CoursewareFailure
    let retry: @Sendable () async -> Void

    var body: some View {
        StudAppErrorState(
            title: self.title,
            message: self.message,
            retry: .init("feat.courseware.error.retry") { await self.retry() }
        )
    }

    private var title: LocalizedStringResource {
        self.failure == .unavailable ? "feat.courseware.unavailable.title" : "feat.courseware.error.title"
    }

    private var message: LocalizedStringResource {
        switch self.failure {
        case .transient: "feat.courseware.error.offline"
        case .unauthorized: "feat.courseware.error.auth"
        case .unavailable: "feat.courseware.unavailable.message"
        case .rejected, .invalidId, .refused: "feat.courseware.error.generic"
        }
    }
}
