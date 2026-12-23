//
//  CourseCatalogueView.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  "Directory" tab of the courses split. Students and tutors browse
//  the Stud.IP course directory, search courses and lecturers, open
//  details and enrol. Lecturers don't see the tab –
//  ``CoursesRootView`` hides it based on role.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct CourseCatalogueView: View {
    @Bindable var viewModel: CourseCatalogueViewModel

    /// Tap on a result row pushes a catalogue detail. Wired by
    /// `CoursesRootView` to append `.catalogueCourseDetail(id)`.
    var onSelectCourse: ((String) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            self.subBar
            Divider()
            self.content
        }
        .onChange(of: self.viewModel.searchText) { _, _ in
            self.viewModel.runSearchDebounced()
        }
        .task {
            // Load the root level on first appearance so the
            // browse pane has data ready when the user clears the
            // search box.
            if case .idle = self.viewModel.browseState {
                await self.viewModel.loadBrowseLevel()
            }
        }
    }

    // MARK: - Sub bar (semester picker + search)

    /// Search field stacked under a compact semester picker. Every
    /// catalogue load – search and browse – runs against this
    /// semester, so the user has to be able to see it (and switch
    /// it) without leaving the tab. The previous layout buried the
    /// selection inside the view-model and left users guessing
    /// which run of the catalogue they were looking at.
    private var subBar: some View {
        VStack(spacing: Spacing.s) {
            self.semesterPicker
            StudAppSearchField(
                text: self.$viewModel.searchText,
                placeholder: "feat.courses.catalogue.search.placeholder",
                clearA11yLabel: "feat.courses.catalogue.search.clear.a11y_label"
            )
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.m)
    }

    /// Menu-style picker. We avoid the segmented variant because
    /// the semester count grows over time – universities keep old
    /// semesters around for archive browsing – and a five-or-more
    /// segments row hits the 320-pt mobile-first floor very hard.
    @ViewBuilder
    private var semesterPicker: some View {
        if self.viewModel.availableSemesters.isNotEmpty {
            Menu {
                ForEach(self.viewModel.availableSemesters, id: \.id) { semester in
                    Button {
                        Task { await self.viewModel.selectSemester(semester.id) }
                    } label: {
                        if semester.id == self.viewModel.selectedSemesterId {
                            Label {
                                Text(verbatim: semester.title)
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                        } else {
                            Text(verbatim: semester.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: Spacing.s) {
                    Image(systemName: "calendar")
                        .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                        .foregroundStyle(StudAppColor.brand)
                        .accessibilityHidden(true)
                    Text(verbatim: self.viewModel.selectedSemesterTitle
                        ?? String(localized: "feat.courses.catalogue.semester.fallback"))
                        .font(StudAppFont.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: Spacing.xs)
                    Image(systemName: "chevron.up.chevron.down")
                        .studAppSymbolFont(size: 12, weight: .semibold, relativeTo: .caption)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: HitTarget.minimum)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(StudAppColor.backgroundSecondary)
                )
            }
            // Inherited MainTabView brand-tint cancelled so the
            // label renders in `.primary` (white/black per scheme)
            // instead of brand-purple.
            .tint(Color.primary)
            .accessibilityLabel(Text("feat.courses.catalogue.semester.a11y_label"))
            .accessibilityHint(Text("feat.courses.catalogue.semester.a11y_hint"))
        }
    }

    // MARK: - Content

    /// Search is the front-runner whenever the user has typed
    /// anything search-worthy. Otherwise the browse pane owns the
    /// content slot – that way the catalogue feels useful even
    /// with an empty search field.
    @ViewBuilder
    private var content: some View {
        switch self.viewModel.searchState {
        case .idle:
            self.browseContent
        case .searching:
            self.searchingState
        case let .results(rows):
            self.resultsList(rows: rows)
        case let .empty(query):
            self.emptyState(query: query)
        case let .error(messageKey):
            self.errorState(messageKey: messageKey)
        }
    }

    /// Browse-tree content – visible whenever the search box is
    /// empty / below the 3-char minimum.
    private var browseContent: some View {
        VStack(spacing: 0) {
            if self.viewModel.browseStack.isNotEmpty {
                self.breadcrumbBar
                Divider()
            }
            switch self.viewModel.browseState {
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .nodes(nodes):
                if nodes.isEmpty {
                    self.browseEmptyState
                } else {
                    self.nodesList(nodes: nodes)
                }
            case let .courses(rows):
                if rows.isEmpty {
                    self.browseEmptyState
                } else {
                    self.resultsList(rows: rows)
                }
            case let .error(messageKey):
                self.errorState(messageKey: messageKey)
            }
        }
    }

    /// Back-button + path strip above the browse content.
    private var breadcrumbBar: some View {
        HStack(spacing: Spacing.s) {
            Button {
                Task { await self.viewModel.popBrowseNode() }
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "chevron.backward")
                        .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .footnote)
                    Text("feat.courses.catalogue.browse.back")
                        .font(StudAppFont.footnote.weight(.medium))
                }
                .foregroundStyle(StudAppColor.brand)
                .contentShape(Rectangle())
                .frame(minHeight: HitTarget.minimum)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("feat.courses.catalogue.browse.back.a11y_label"))

            Text(verbatim: self.viewModel.browseStack
                .map(\.name)
                .joined(separator: " › ")
            )
            .font(StudAppFont.footnote)
            .foregroundStyle(StudAppColor.textSecondary)
            .lineLimit(1)
            .truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.xs)
    }

    private func nodesList(nodes: [StudyAreaNode]) -> some View {
        ScrollView {
            LazyVStack(spacing: Spacing.s) {
                ForEach(nodes) { node in
                    Button {
                        Task { await self.viewModel.openBrowseNode(node) }
                    } label: {
                        StudyAreaNodeRow(node: node)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
        }
    }

    private var browseEmptyState: some View {
        StudAppEmptyState(
            systemImage: "folder",
            title: "feat.courses.catalogue.browse.empty.title",
            description: "feat.courses.catalogue.browse.empty.body"
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchingState: some View {
        VStack(spacing: Spacing.m) {
            ProgressView()
            Text("feat.courses.catalogue.search.in_progress")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func resultsList(rows: [CourseCatalogueResult]) -> some View {
        ScrollView {
            LazyVStack(spacing: Spacing.s) {
                ForEach(rows) { row in
                    CatalogueResultRow(result: row) {
                        self.onSelectCourse?(row.id)
                    }
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
        }
    }

    private func emptyState(query: String) -> some View {
        StudAppEmptyState(
            systemImage: "magnifyingglass",
            title: "feat.courses.catalogue.search.empty.title",
            description: "feat.courses.catalogue.search.empty.body \(query)"
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(messageKey: String) -> some View {
        StudAppErrorState(
            title: "feat.courses.catalogue.search.error.title",
            message: LocalizedStringResource(String.LocalizationValue(messageKey)),
            retry: .init("feat.courses.catalogue.search.retry") {
                await self.viewModel.runSearchImmediate(query: self.viewModel.searchText)
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var featureRows: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("feat.courses.catalogue.preview.section_title")
                .font(StudAppFont.footnote.weight(.semibold))
                .foregroundStyle(StudAppColor.textSecondary)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)

            self.featureRow(
                icon: "list.bullet.indent",
                title: "feat.courses.catalogue.preview.tree.title",
                subtitle: "feat.courses.catalogue.preview.tree.body"
            )
            self.featureRow(
                icon: "magnifyingglass",
                title: "feat.courses.catalogue.preview.search.title",
                subtitle: "feat.courses.catalogue.preview.search.body"
            )
            self.featureRow(
                icon: "calendar.badge.clock",
                title: "feat.courses.catalogue.preview.semester.title",
                subtitle: "feat.courses.catalogue.preview.semester.body"
            )
            self.featureRow(
                icon: "person.crop.circle.badge.plus",
                title: "feat.courses.catalogue.preview.join.title",
                subtitle: "feat.courses.catalogue.preview.join.body"
            )
        }
    }

    private func featureRow(
        icon: String,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: icon)
                .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                .foregroundStyle(StudAppColor.brand)
                .frame(width: 24, alignment: .center)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(StudAppFont.subheadline.weight(.medium))
                Text(subtitle)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Result row

/// Single catalogue search result. Tap on the title block pushes
/// the catalogue detail; the optional "Open in Stud.IP" link
/// stays at the bottom of the card for the direct enrolment flow.
/// Apple-HIG-conform: the external link uses the
/// `arrow.up.right.square` glyph.
private struct CatalogueResultRow: View {
    let result: CourseCatalogueResult
    let onSelect: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        Button(action: self.onSelect) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: self.result.displayTitle)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)

                if let subtitle = self.result.subtitle {
                    Text(verbatim: subtitle)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(2)
                }

                if let number = self.result.courseNumber, number.isNotEmpty {
                    Text("feat.courses.catalogue.row.number \(number)")
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.m)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(StudAppColor.backgroundSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.secondary.opacity(0.10), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("feat.courses.catalogue.row.tap.a11y_hint"))
    }
}

// MARK: - Browse-tree row

/// Single study-area node row. Inner nodes (`hasChildren`) render
/// with a chevron-disclosure; leaf nodes read as "open the courses
/// list here". Stud.IP 6.x's `TreeNode` schema dropped the
/// `type-name` field so the second-line subtitle would always be
/// empty – keep the row tidy with a single line.
private struct StudyAreaNodeRow: View {
    let node: StudyAreaNode

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: self.node.hasChildren ? "folder" : "graduationcap")
                .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                .foregroundStyle(StudAppColor.brand)
                .frame(width: 24, alignment: .center)
                .accessibilityHidden(true)

            Text(verbatim: self.node.name)
                .font(StudAppFont.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.s)
        .padding(.horizontal, Spacing.m)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(StudAppColor.backgroundSecondary)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.secondary.opacity(0.10), lineWidth: 0.5)
        )
        .contentShape(Rectangle())
    }
}

#if DEBUG

    #Preview("Verzeichnis – Skeleton") {
        CourseCatalogueView(viewModel: CourseCatalogueViewModel())
    }

#endif
