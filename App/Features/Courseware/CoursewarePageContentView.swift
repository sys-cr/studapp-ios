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

    var body: some View {
        ForEach(self.page.containers) { container in
            switch container.kind {
            case .list:
                ForEach(Array(container.sections.enumerated()), id: \.offset) { _, section in
                    CoursewareSectionRows(section: section)
                }
            case .accordion:
                ForEach(Array(container.sections.enumerated()), id: \.offset) { _, section in
                    CoursewareAccordionSection(section: section)
                }
            case .tabs:
                ForEach(Array(container.sections.enumerated()), id: \.offset) { _, section in
                    if section.name.isEmpty == false {
                        CoursewareSectionHeading(text: section.name)
                    }
                    CoursewareSectionRows(section: section)
                }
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

/// One row: HTML, a picture, a cut-off note or a block.
struct CoursewareRowView: View {
    let row: CoursewareRow
    @Environment(\.coursewareActions) private var actions
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        switch self.row {
        case let .html(_, html):
            SafeHtmlBodyView(
                html: CoursewareFileLinkIcons.filled(html, colorScheme: self.colorScheme, scale: self.displayScale),
                linkHandler: { url in
                    // Files of the instance open in the app, like a download block's.
                    guard let request = CoursewareFileLinkIcons.request(for: url) else { return false }
                    self.actions.openFile(request)
                    return true
                }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        case let .image(_, image):
            CoursewareImageView(image: image, loader: self.actions.images)
        case let .externalImage(_, url, alt):
            CoursewareExternalImageRow(url: url, alt: alt)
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

private struct CoursewareExternalImageRow: View {
    let url: URL?
    let alt: String

    var body: some View {
        if let url {
            Link(destination: url) {
                self.label.foregroundStyle(StudAppColor.accentOnSoft)
            }
            .accessibilityHint(Text("feat.courseware.web.a11y_hint"))
        } else {
            self.label.foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private var label: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("feat.courseware.image.external")
                    .font(StudAppFont.subheadline.weight(.semibold))
                if self.alt.isEmpty == false {
                    Text(verbatim: self.alt).font(StudAppFont.footnote)
                }
            }
        } icon: {
            Image(systemName: "photo").accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
    }
}
