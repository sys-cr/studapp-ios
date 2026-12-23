//
//  CoursewareBlockViews.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Native views per block type (the Courseware block table). Colours, icons and
//  animations of the web blocks are dropped on purpose: the app theme
//  carries meaning instead of colour and nothing moves on its
//  own. Text other than `text` blocks is plain text.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct CoursewareBlockView: View {
    let block: CoursewareBlock
    @Environment(\.coursewareActions) private var actions

    var body: some View {
        switch self.block.content {
        case .text:
            // Text blocks are rendered as rows (`CoursewareRow`).
            EmptyView()
        case let .headline(headline):
            CoursewareHeadlineView(headline: headline, loader: self.actions.images)
        case let .link(link):
            CoursewareLinkRow(link: link)
        case let .internalLink(title, target):
            self.internalLink(title: title, target: target)
        case let .file(file):
            CoursewareFileRow(title: file.title, detail: file.info, symbol: "doc.text") {
                self.actions.openFile(CoursewareFileRequest(fileId: file.fileId, title: file.title, kind: .document))
            }
        case let .media(media):
            CoursewareFileRow(
                title: media.title,
                detail: "",
                symbol: media.kind == .audio ? "play.circle" : "play.rectangle"
            ) {
                self.actions.openFile(CoursewareFileRequest(fileId: media.fileId, title: media.title, kind: .media))
            }
        case let .keyPoint(keyPoint):
            CoursewareKeyPointView(keyPoint: keyPoint)
        case let .code(content, language):
            CoursewareCodeView(content: content, language: language)
        case let .date(date, style):
            CoursewareDateView(date: date, style: style)
        case let .typewriter(typewriter):
            CoursewareTypewriterView(typewriter: typewriter)
        case let .tableOfContents(title):
            self.tableOfContents(title: title)
        case let .timeline(timeline):
            CoursewareTimelineView(timeline: timeline)
        case let .folder(title, files):
            CoursewareFolderView(title: title, files: files)
        case let .blubber(threadId):
            CoursewareFileRow(title: self.block.title, detail: "", symbol: "bubble.left.and.bubble.right") {
                self.actions.openBlubber(threadId)
            }
        case let .confirm(text):
            self.confirm(text: text)
        case let .chart(chart):
            CoursewareChartView(chart: chart)
        case let .gallery(gallery):
            CoursewareGalleryView(gallery: gallery)
        case let .dialogCards(cards):
            CoursewareDialogCardsView(cards: cards)
        case let .comparison(comparison):
            CoursewareComparisonView(comparison: comparison)
        case let .imageMap(map):
            CoursewareImageMapView(map: map)
        case let .canvas(canvas):
            CoursewareCanvasView(canvas: canvas, blockTitle: self.block.title)
        case let .fallback(fallback):
            CoursewareFallbackRow(fallback: fallback, title: self.block.title)
        }
    }

    /// The statement as text; confirming writes progress, so it opens the web.
    private func confirm(text: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            if text.isEmpty == false {
                Text(verbatim: text)
                    .font(StudAppFont.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            CoursewareFallbackRow(
                fallback: CoursewareFallback(reason: .confirm, blockType: self.block.type),
                title: self.block.title
            )
        }
    }

    @ViewBuilder
    private func internalLink(title: String, target: String) -> some View {
        if self.actions.containsPage(target) {
            CoursewareFileRow(title: title, detail: "", symbol: "arrow.turn.down.right") {
                self.actions.openPage(target)
            }
        } else {
            CoursewareFallbackRow(fallback: CoursewareFallback(reason: .needsWeb, blockType: "link"), title: title)
        }
    }

    @ViewBuilder
    private func tableOfContents(title: String) -> some View {
        let children = self.actions.children()
        if children.isEmpty == false {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: title)
                    .font(StudAppFont.headline)
                    .accessibilityAddTraits(.isHeader)
                CoursewarePageList(nodes: children, onOpen: self.actions.openPage)
            }
        }
    }
}

// MARK: - Code, date

/// Monospace, scrolls sideways; VoiceOver reads it as one piece.
private struct CoursewareCodeView: View {
    let content: String
    let language: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if self.language.isEmpty == false {
                Text(verbatim: self.language)
                    .font(StudAppFont.caption.weight(.semibold))
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            ScrollView(.horizontal) {
                Text(verbatim: self.content)
                    .font(StudAppFont.code)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: true, vertical: true)
                    .textSelection(.enabled)
                    .padding(Spacing.m)
            }
            .background(
                StudAppColor.backgroundSecondary,
                in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("feat.courseware.code.a11y_label \(self.language)"))
        .accessibilityValue(Text(verbatim: self.content))
    }
}

/// Localised date and time; a countdown is a static relative text.
private struct CoursewareDateView: View {
    let date: Date
    let style: CoursewareDateStyle
    @Environment(\.studAppPinnedNow) private var pinnedNow

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                if self.style == .countdown {
                    Text(verbatim: self.relative)
                        .font(StudAppFont.headline)
                }
                Text(self.date, format: .dateTime.weekday(.wide).day().month(.wide).year().hour().minute())
                    .font(self.style == .countdown ? StudAppFont.subheadline : StudAppFont.headline)
                    .foregroundStyle(self.style == .countdown ? StudAppColor.textSecondary : .primary)
            }
        } icon: {
            Image(systemName: "calendar").accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var relative: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: self.date, relativeTo: self.pinnedNow ?? Date())
    }
}

// MARK: - Folder

private struct CoursewareFolderView: View {
    let title: String
    let files: [CoursewareFolderFile]
    @Environment(\.coursewareActions) private var actions

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Label {
                Text(verbatim: self.title).font(StudAppFont.headline)
            } icon: {
                Image(systemName: "folder").accessibilityHidden(true)
            }
            .accessibilityAddTraits(.isHeader)
            if self.files.isEmpty {
                Text("feat.courseware.folder.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            ForEach(self.files) { file in
                Button {
                    self.actions.openFile(CoursewareFileRequest(
                        fileId: file.id,
                        title: file.name,
                        kind: CoursewareFileRequest.Kind(mimeType: file.mimeType)
                    ))
                } label: {
                    HStack(spacing: Spacing.m) {
                        StudAppFileTypeIcon(mimeType: file.mimeType)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: file.name)
                                .font(StudAppFont.body)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Text(verbatim: ByteCountFormatter.string(fromByteCount: file.filesize, countStyle: .file))
                                .font(StudAppFont.footnote)
                                .foregroundStyle(StudAppColor.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(Text("feat.courseware.file.a11y_hint"))
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studAppAuroraRim()
    }
}

// MARK: - Rows

/// A tappable row: file, media, internal link, chat.
struct CoursewareFileRow: View {
    let title: String
    let detail: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: Spacing.m) {
                Image(systemName: self.symbol)
                    .studAppSymbolFont(size: 20, weight: .regular, relativeTo: .title3)
                    .foregroundStyle(StudAppColor.accentOnSoft)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: self.title)
                        .font(StudAppFont.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if self.detail.isEmpty == false {
                        Text(verbatim: self.detail)
                            .font(StudAppFont.footnote)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
            .studAppAuroraRim()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// External target: title and host; opens only when safe, else text only.
private struct CoursewareLinkRow: View {
    let link: CoursewareExternalLink

    var body: some View {
        if let url = self.link.url {
            Link(destination: url) { self.label(open: true) }
                .accessibilityHint(Text("feat.courseware.web.a11y_hint"))
        } else {
            self.label(open: false)
        }
    }

    private func label(open: Bool) -> some View {
        HStack(spacing: Spacing.m) {
            Image(systemName: "link")
                .studAppSymbolFont(size: 17, weight: .semibold, relativeTo: .body)
                .foregroundStyle(open ? StudAppColor.accentOnSoft : StudAppColor.textSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: self.link.title)
                    .font(StudAppFont.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(verbatim: self.subtitle)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
            if open {
                Image(systemName: "arrow.up.right.square")
                    .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                    .foregroundStyle(StudAppColor.accentOnSoft)
                    .accessibilityHidden(true)
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
        .studAppAuroraRim()
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        self.link.provider.isEmpty ? self.link.displayText : "\(self.link.provider) · \(self.link.displayText)"
    }
}

/// Content the app does not show: title, symbol, "Open in browser".
struct CoursewareFallbackRow: View {
    let fallback: CoursewareFallback
    let title: String
    @Environment(\.coursewareActions) private var actions
    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin

    var body: some View {
        Button {
            if let url = self.actions.pageWebURL {
                OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)(url)
            }
        } label: {
            HStack(alignment: .top, spacing: Spacing.m) {
                Image(systemName: self.symbol)
                    .studAppSymbolFont(size: 17, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(verbatim: self.name)
                        .font(StudAppFont.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    if self.fallback.text.isEmpty == false {
                        Text(verbatim: self.fallback.text)
                            .font(StudAppFont.subheadline)
                            .foregroundStyle(.primary)
                    }
                    Text(self.cta)
                        .font(StudAppFont.subheadline.weight(.semibold))
                        .foregroundStyle(self.actions.pageWebURL == nil ? StudAppColor.textSecondary : StudAppColor
                            .accentOnSoft)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
            .studAppAuroraRim()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(self.actions.pageWebURL == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("feat.courseware.fallback.a11y_label \(self.name)"))
        .accessibilityValue(Text(verbatim: self.fallback.text))
        .accessibilityHint(Text("feat.courseware.web.a11y_hint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("courseware.fallback")
    }

    private var cta: LocalizedStringKey {
        self.fallback.reason == .confirm ? "feat.courseware.fallback.confirm" : "feat.courseware.web.open"
    }

    private var symbol: String {
        switch self.fallback.reason {
        case .confirm: "checkmark.circle"
        case .moreContent: "ellipsis.circle"
        case .needsWeb, .unsupportedType: "safari"
        }
    }

    /// The block's own title, else a translated type name.
    private var name: String {
        if self.fallback.reason == .moreContent { return String(localized: "feat.courseware.fallback.more") }
        if self.title.isEmpty == false { return self.title }
        return CoursewareBlockTypeName.name(for: self.fallback.blockType)
    }
}

/// Translated names of block types for rows without a title.
enum CoursewareBlockTypeName {
    static func name(for type: String) -> String {
        switch type {
        case "gallery": String(localized: "feat.courseware.block_type.gallery")
        case "chart": String(localized: "feat.courseware.block_type.chart")
        case "lti": String(localized: "feat.courseware.block_type.lti")
        case "canvas": String(localized: "feat.courseware.block_type.canvas")
        case "confirm": String(localized: "feat.courseware.block_type.confirm")
        default: String(localized: "feat.courseware.block_type.other")
        }
    }
}
