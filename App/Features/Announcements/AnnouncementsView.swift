//
//  AnnouncementsView.swift
//  App / Features / Announcements
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Clustered list of Stud.IP announcements.
//
//  Pure presentation view without business logic. Consumes an
//  `AnnouncementsViewState`, a course-title lookup, a read-state
//  predicate, and exposes selection/retry callbacks.
//
//  Layout:
//    - Sub bar: always-visible inline search field (matches the Files
//      tab pattern). Search filters on topic, body, and the course
//      title context.
//    - Body: clustered cards. The "Hochschulweit" cluster (global
//      news, no `seminarId`) always sits at the top; course-specific
//      clusters follow, sorted by their most-recent post so the most
//      active courses bubble up.
//    - Inside each cluster: unread announcements first, then read,
//      both sub-sorted by `chdate` descending.
//    - Crop per cluster to `initialDisplayLimit` rows + a per-cluster
//      "Mehr laden" expand row. Searching disables the crop – the
//      user gets every match.
//
//  Constraints:
//    - Full VoiceOver, hit targets ≥ 44 pt
//    - iPhone SE (375 pt) without overflow, stress test 320 pt
//    - All user-facing strings via `Localizable.xcstrings`
//    - Status never via color alone – unread indicator is a brand dot
//      PLUS a bold topic line; read rows lose both signals.
//    - Body is sanitized on delivery (see domain construction in
//      `Announcement.from(resource:...)`); the list renders only the
//      plain-text snippet.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Root presentation of the news list.
struct AnnouncementsView: View {
    let state: AnnouncementsViewState
    @Binding var searchText: String
    let onSelect: (Announcement) -> Void
    let onRetry: @Sendable () async -> Void

    /// `courseId → title` lookup so the list can both (1) label
    /// course-specific clusters with the course title and (2) match
    /// the title in the local search filter.
    let courseTitles: [String: String]

    /// Read-state predicate supplied by the view model. The list uses
    /// it to put unread items at the top of each cluster.
    let isRead: (Announcement) -> Bool

    /// Optional close affordance for modal presentations
    /// (`fullScreenCover` from the home cover). Pure tab-context
    /// callers leave this `nil`; the nav bar then has no leading slot.
    var onClose: (() -> Void)?

    /// Bulk-select mode toggle. When `true`, rows toggle their entry
    /// in `selectedIds` instead of opening the detail. The action-menu
    /// in the cover header drives this. Bound via `@Binding` so the
    /// caller can flip it off after the bulk-mark.
    var editMode: Binding<Bool>?

    /// Selected announcement IDs in edit mode. Cleared when edit mode
    /// leaves. Bound so the cover's footer bar can run the bulk-mark
    /// against the current selection.
    var selectedIds: Binding<Set<String>>?

    /// Optional trailing action-menu builder. Modal hosts pass a
    /// `StudAppHeaderActionMenu` here – the env-driven default
    /// (`studAppMainToolbar.trailingMenu`) is bypassed in that case.
    var trailingMenu: (@MainActor () -> AnyView)?

    /// Initial visible row count per cluster before "Mehr laden".
    /// Matches the Files-tab pattern.
    private static let initialDisplayLimit: Int = 4

    /// Cluster IDs that the user has manually expanded.
    @State private var expandedClusterIds: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            self.subBar
            self.content
        }
        // Unified nav bar – same chrome as the
        // Messages / Files / Courses tab roots so the announcements
        // sheet feels part of the same family. The system bar is
        // hidden by the modifier. Modal callers supply `onClose`
        // so the user has an explicit affordance back to the
        // overview (replaces the missing system back-button in the
        // `fullScreenCover` host).
        .studAppMainNavBar(
            title: "feat.announcements.list.title",
            leading: {
                if let onClose {
                    StudAppBackButton(
                        title: "feat.announcements.back",
                        a11yLabel: "feat.announcements.back.a11y",
                        action: onClose
                    )
                }
            },
            trailing: {
                if let trailingMenu {
                    trailingMenu()
                }
            }
        )
    }

    // MARK: - Sub bar (search)

    private var subBar: some View {
        VStack(spacing: 0) {
            self.searchField
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.m)
                .padding(.bottom, Spacing.s + 2)
            Divider()
        }
    }

    private var searchField: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass")
                .imageScale(.small)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            TextField(
                "feat.announcements.search.placeholder",
                text: self.$searchText
            )
            .textFieldStyle(.plain)
            .autocorrectionDisabled(true)
            .submitLabel(.search)
            if !self.searchText.isEmpty {
                Button {
                    self.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                }
                .accessibilityLabel(Text("feat.announcements.search.clear.a11y_label"))
            }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(minHeight: HitTarget.minimum)
        .studAppMaterialBackground(.thin, in: Capsule())
        .overlay(
            Capsule().strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        )
    }

    // MARK: - Content states

    @ViewBuilder
    private var content: some View {
        switch self.state {
        case .loading:
            StudAppLoadingIndicator(
                title: "feat.announcements.loading.message",
                a11yLabel: "feat.announcements.loading.a11y_label"
            )
        case let .loaded(items):
            if items.isEmpty {
                self.emptyView(filtered: false)
            } else {
                let clusters = self.clusters(from: items)
                if clusters.isEmpty {
                    self.emptyView(filtered: true)
                } else {
                    self.clusterScrollView(clusters)
                }
            }
        case let .error(message):
            StudAppErrorState(
                title: "feat.announcements.error.title",
                message: LocalizedStringResource(String.LocalizationValue(message)),
                retry: .init("feat.announcements.error.retry") {
                    await self.onRetry()
                }
            )
        }
    }

    @ViewBuilder
    private func emptyView(filtered: Bool) -> some View {
        if filtered {
            StudAppEmptyState(
                systemImage: "magnifyingglass",
                title: "feat.announcements.empty.search.title",
                description: "feat.announcements.empty.search.description"
            )
        } else {
            StudAppEmptyState(
                systemImage: "megaphone",
                title: "feat.announcements.empty.title",
                description: "feat.announcements.empty.description",
                primaryAction: .init("feat.announcements.empty.retry") {
                    await self.onRetry()
                }
            )
        }
    }

    // MARK: - Cluster scroll body

    private func clusterScrollView(_ clusters: [AnnouncementCluster]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.l) {
                ForEach(clusters) { cluster in
                    self.clusterSection(cluster)
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
        }
        .scrollContentBackground(.hidden)
    }

    private func clusterSection(_ cluster: AnnouncementCluster) -> some View {
        let isExpanded = self.expandedClusterIds.contains(cluster.id)
        let visible: [Announcement] = isExpanded
            ? cluster.items
            : Array(cluster.items.prefix(Self.initialDisplayLimit))
        let hiddenCount = cluster.items.count - visible.count

        return VStack(alignment: .leading, spacing: Spacing.s) {
            self.clusterHeader(cluster)
            LazyVStack(spacing: Spacing.s) {
                ForEach(visible, id: \.self) { item in
                    self.row(for: item)
                }
                if hiddenCount > 0 {
                    self.loadMoreRow(for: cluster)
                }
            }
        }
    }

    /// Resolves an announcement to a tappable row. In edit mode the
    /// row toggles selection; otherwise it opens the detail via
    /// `onSelect`. The selection checkbox uses the standard SF Symbol
    /// pair so VoiceOver picks it up automatically.
    @ViewBuilder
    private func row(for item: Announcement) -> some View {
        let isEditing = self.editMode?.wrappedValue ?? false
        let isSelected = self.selectedIds?.wrappedValue.contains(item.id) ?? false
        Button {
            if isEditing {
                self.toggleSelection(item.id)
            } else {
                self.onSelect(item)
            }
        } label: {
            HStack(spacing: Spacing.s) {
                if isEditing {
                    Image(systemName: isSelected
                        ? "checkmark.circle.fill"
                        : "circle")
                        .font(StudAppFont.lato(size: 22, weight: .regular))
                        .foregroundStyle(isSelected
                            ? StudAppColor.brand
                            : StudAppColor.textSecondary)
                        .accessibilityHidden(true)
                }
                AnnouncementListRow(
                    announcement: item,
                    isRead: self.isRead(item)
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isEditing
            ? (isSelected ? [.isSelected, .isButton] : .isButton)
            : .isButton)
    }

    private func toggleSelection(_ id: String) {
        guard let selectedIds else { return }
        if selectedIds.wrappedValue.contains(id) {
            selectedIds.wrappedValue.remove(id)
        } else {
            selectedIds.wrappedValue.insert(id)
        }
    }

    private func clusterHeader(_ cluster: AnnouncementCluster) -> some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: cluster.kind.icon)
                .imageScale(.small)
                .foregroundStyle(StudAppColor.brand)
                .accessibilityHidden(true)
            Text(verbatim: cluster.title)
                .font(StudAppFont.subheadline.weight(.semibold))
                .foregroundStyle(StudAppColor.textSecondary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .frame(minHeight: HitTarget.minimum * 0.6)
    }

    private func loadMoreRow(for cluster: AnnouncementCluster) -> some View {
        Button {
            self.expandedClusterIds.insert(cluster.id)
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "ellipsis.circle")
                    .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text("feat.announcements.list.load_more")
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s + 2)
            .frame(minHeight: HitTarget.minimum)
            // Light text on a solid brand background; the brand color
            // adapts to light/dark, white text keeps contrast in both.
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(StudAppColor.brand)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Cluster computation

    private func clusters(from items: [Announcement]) -> [AnnouncementCluster] {
        AnnouncementClustering.clusters(
            from: items,
            searchText: self.searchText,
            courseTitles: self.courseTitles,
            isRead: self.isRead,
            fixedTitles: .init(
                global: String(localized: "feat.announcements.cluster.global.title"),
                unknownCourse: String(localized: "feat.announcements.cluster.unknown_course.title")
            )
        )
    }
}

// MARK: - AnnouncementListRow

/// Single news row – liquid-glass card, brand dot for unread, bold
/// topic for unread, plain-text snippet, relative timestamp.
struct AnnouncementListRow: View {
    let announcement: Announcement
    let isRead: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            self.unreadIndicator

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: self.announcement.topic)
                    .font(StudAppFont.body)
                    .fontWeight(self.isRead ? .regular : .semibold)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if !self.announcement.bodyPlain.isEmpty {
                    Text(verbatim: self.announcement.bodyPlain)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(2)
                }

                StudAppRelativeTimestamp(date: self.announcement.chdate, action: .received)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }

            Spacer(minLength: Spacing.s)

            Image(systemName: "chevron.right")
                .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s + 2)
        .frame(minHeight: HitTarget.minimum)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.cardBackground)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.announcement.topic))
        .accessibilityValue(self.accessibilityValue)
        .accessibilityHint(Text("feat.announcements.row.a11y_hint"))
        .accessibilityAddTraits(.isButton)
    }

    /// Status not by color alone: the dot fades to clear when read,
    /// and the topic loses its bold weight – two-channel signal so
    /// "unread" stays detectable in high-contrast mode.
    private var unreadIndicator: some View {
        Circle()
            .fill(self.isRead ? Color.clear : StudAppColor.brand)
            .frame(width: 8, height: 8)
            .padding(.top, 7)
            .accessibilityHidden(true)
    }

    private var accessibilityValue: Text {
        let status: LocalizedStringKey = self.isRead
            ? "feat.announcements.row.read.a11y"
            : "feat.announcements.row.unread.a11y"
        return Text(status) + Text(verbatim: " ") + Text(verbatim: self.announcement.bodyPlain)
    }

    private static var cardBackground: some View {
        ZStack {
            Color.clear
                .studAppMaterialBackground(
                    .ultraThin,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}
