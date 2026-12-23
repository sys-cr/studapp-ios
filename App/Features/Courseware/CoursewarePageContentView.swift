//
//  CoursewarePageContentView.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The sections of a page in `position` order: a list puts its blocks one
//  below the other; an accordion becomes expandable groups per section
//  name (VoiceOver announces expanded/collapsed); tabs stack on the phone
//  with a heading per section name.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// What block views can ask the reader to do.
struct CoursewareActions {
    var openPage: (String) -> Void = { _ in }
    var containsPage: (String) -> Bool = { _ in false }
    var children: () -> [CoursewareNode] = { [] }
    var openFile: (CoursewareFileRequest) -> Void = { _ in }
    var openBlubber: (String) -> Void = { _ in }
    /// The current page in the web; every fallback row opens it.
    var pageWebURL: URL?
    var images: (any CoursewareImageLoading)?
}

private struct CoursewareActionsKey: EnvironmentKey {
    static let defaultValue = CoursewareActions()
}

extension EnvironmentValues {
    var coursewareActions: CoursewareActions {
        get { self[CoursewareActionsKey.self] }
        set { self[CoursewareActionsKey.self] = newValue }
    }
}

struct CoursewarePageContentView: View {
    let page: CoursewarePage
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if self.sizeClass == .regular {
            // Wide screens follow the web: half-width sections side by side.
            ForEach(Array(CoursewareContainer.rows(self.page.containers).enumerated()), id: \.offset) { _, row in
                CoursewareContainerRow(containers: row)
            }
        } else {
            ForEach(self.page.containers) { container in
                CoursewareContainerContent(container: container)
            }
        }
        if self.page.omittedBlockCount > 0 {
            CoursewareFallbackRow(
                fallback: CoursewareFallback(reason: .moreContent, blockType: "more"),
                title: ""
            )
        }
    }
}

/// One row of a wide page: a full-width section, a half-width one (left or
/// centred), or two half-width sections side by side.
private struct CoursewareContainerRow: View {
    let containers: [CoursewareContainer]

    var body: some View {
        if self.containers.count == 2 {
            HStack(alignment: .top, spacing: Spacing.l) {
                ForEach(self.containers) { container in
                    self.column(container).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else if let container = self.containers.first {
            switch container.width {
            case .full:
                CoursewareContainerContent(container: container)
            case .half, .halfCenter:
                // Half of the scroll view's width, so a lone half matches the halves of a pair.
                self.column(container)
                    .containerRelativeFrame(.horizontal, count: 2, spacing: Spacing.l)
                    .frame(maxWidth: .infinity, alignment: container.width == .half ? .leading : .center)
            }
        }
    }

    private func column(_ container: CoursewareContainer) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            CoursewareContainerContent(container: container)
        }
    }
}

/// The sections of one container, as its kind shows them.
private struct CoursewareContainerContent: View {
    let container: CoursewareContainer

    var body: some View {
        switch self.container.kind {
        case .list:
            ForEach(Array(self.container.sections.enumerated()), id: \.offset) { _, section in
                CoursewareSectionRows(section: section)
            }
        case .accordion:
            ForEach(Array(self.container.sections.enumerated()), id: \.offset) { _, section in
                CoursewareAccordionSection(section: section)
            }
        case .tabs:
            ForEach(Array(self.container.sections.enumerated()), id: \.offset) { _, section in
                if section.name.isEmpty == false {
                    CoursewareSectionHeading(text: section.name)
                }
                CoursewareSectionRows(section: section)
            }
        }
    }
}

/// The rows of one section; consecutive text shares one web view.
struct CoursewareSectionRows: View {
    let section: CoursewareSection

    var body: some View {
        ForEach(CoursewareRow.rows(for: self.section.blocks)) { row in
            CoursewareRowView(row: row)
        }
    }
}

private struct CoursewareSectionHeading: View {
    let text: String

    var body: some View {
        Text(verbatim: self.text)
            .font(StudAppFont.title3)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct CoursewareAccordionSection: View {
    let section: CoursewareSection
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: self.$expanded) {
            VStack(alignment: .leading, spacing: Spacing.l) {
                CoursewareSectionRows(section: self.section)
            }
            .padding(.top, Spacing.m)
        } label: {
            Text(verbatim: self.section.name.isEmpty ? " " : self.section.name)
                .font(StudAppFont.headline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
        .tint(StudAppColor.accentOnSoft)
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .studAppAuroraRim()
    }
}

/// One row: text with its pictures, a cut-off note or a block.
struct CoursewareRowView: View {
    let row: CoursewareRow
    @Environment(\.coursewareActions) private var actions

    var body: some View {
        switch self.row {
        case let .richText(_, text):
            CoursewareRichTextView(text: text, loader: self.actions.images)
        case .truncated:
            CoursewareTruncatedRow(url: self.actions.pageWebURL)
        case let .block(block):
            CoursewareBlockView(block: block)
        }
    }
}

private struct CoursewareTruncatedRow: View {
    let url: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("feat.courseware.text.truncated")
                .font(StudAppFont.footnote.weight(.semibold))
                .foregroundStyle(StudAppColor.textSecondary)
            if let url { CoursewareWebButton(url: url) }
        }
    }
}
