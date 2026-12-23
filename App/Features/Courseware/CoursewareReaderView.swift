//
//  CoursewareReaderView.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One unit, page by page. A page shows its own content and below it the
//  list of its sub-pages; previous/next follow the depth-first reading
//  order as in the web; the table of contents shows the whole tree. Pages
//  are replaced in place rather than pushed, so reading a long unit does
//  not stack up dozens of screens. The content scrolls in a lazy stack so
//  a page with 300 blocks only builds what is on screen.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Production entry: builds the model and the file opener.
struct CoursewareReaderScreen: View {
    let dependencies: AppDependencies
    @State private var model: CoursewareReaderModel
    @State private var files: CoursewareFileOpener
    @State private var blubber: CoursewareBlubberOpener

    init(context: CoursewareContext, unit: CoursewareUnit, dependencies: AppDependencies) {
        self.dependencies = dependencies
        self._model = State(initialValue: .live(context: context, unit: unit, dependencies: dependencies))
        self._files = State(initialValue: CoursewareFileOpener(context: context, dependencies: dependencies))
        self._blubber = State(initialValue: CoursewareBlubberOpener(context: context, dependencies: dependencies))
    }

    var body: some View {
        CoursewareReaderView(
            model: self.model,
            images: CoursewareImageLoader(
                context: self.model.context,
                store: self.dependencies.coursewareStore,
                factory: self.dependencies.jsonApiClientFactory,
                downloads: self.dependencies.fileDownloadService
            ),
            onOpenFile: { self.files.open($0) },
            onOpenBlubber: { threadId in
                Task {
                    if await self.blubber.open(threadId: threadId) == false {
                        self.openWebFallback()
                    }
                }
            }
        )
        .task { await self.model.start() }
        .coursewareFilePresentation(self.files, downloads: self.dependencies.fileDownloadService)
        .fullScreenCover(item: self.$blubber.presented) { presented in
            self.blubber.cover(for: presented)
        }
    }

    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin

    private func openWebFallback() {
        if let url = self.model.webURL { OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)(url) }
    }
}

/// The reader; plain model, so previews and reference renders can drive it.
struct CoursewareReaderView: View {
    @Bindable var model: CoursewareReaderModel
    var images: (any CoursewareImageLoading)?
    var onOpenFile: (CoursewareFileRequest) -> Void = { _ in }
    var onOpenBlubber: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin
    @State private var showingContents = false
    @State private var settling = CoursewareTextSettling()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.l) {
                    self.header.id(CoursewareReaderView.topId)
                    Group {
                        self.pageBody
                        self.subPages
                        self.pager
                    }
                    .opacity(self.settling.isSettled ? 1 : 0)
                    .accessibilityHidden(self.settling.isSettled == false)
                }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.l)
            }
            .scrollContentBackground(.hidden)
            .overlay(alignment: .top) {
                if self.settling.isSettled == false {
                    StudAppLoadingIndicator(
                        title: "feat.courseware.loading.message",
                        a11yLabel: "feat.courseware.loading.a11y_label"
                    )
                    .padding(.top, 120)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: self.settling.isSettled)
            .onChange(of: self.model.currentId) { _, _ in
                proxy.scrollTo(CoursewareReaderView.topId, anchor: .top)
            }
            .task(id: self.loadedPageId) { if self.loadedPageId != nil { await self.settling.settle() } }
        }
        .background(StudAppColor.background.ignoresSafeArea())
        .studAppUnifiedNavBar(
            title: "feat.courseware.card.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courseware.reader.back.title",
                    a11yLabel: "feat.courseware.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            trailing: { self.trailing }
        )
        .sheet(isPresented: self.$showingContents) {
            CoursewareContentsSheet(model: self.model) { id in
                self.showingContents = false
                Task { await self.model.open(id) }
            }
        }
        .environment(\.coursewareActions, self.actions)
        .environment(\.coursewareTextSettling, self.settling)
    }

    private static let topId = "courseware.top"

    /// The page on screen once it is loaded; a new value covers it until its texts are laid out.
    private var loadedPageId: String? {
        if case .loaded = self.model.pageState { return self.model.currentId }
        return nil
    }

    private var actions: CoursewareActions {
        CoursewareActions(
            openPage: { id in Task { await self.model.open(id) } },
            containsPage: { self.model.contains($0) },
            children: { self.model.children },
            openFile: self.onOpenFile,
            openBlubber: self.onOpenBlubber,
            pageWebURL: self.model.webURL,
            images: self.images
        )
    }

    // MARK: - Bar

    private var trailing: some View {
        HStack(spacing: Spacing.s) {
            Button { self.showingContents = true } label: {
                Image(systemName: "list.bullet.indent")
                    .studAppSymbolFont(size: 17, weight: .semibold, relativeTo: .body)
                    .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                    .contentShape(Rectangle())
            }
            .disabled(self.model.tree == nil)
            .accessibilityLabel(Text("feat.courseware.contents.title"))
            .accessibilityIdentifier("courseware.contents")
            if let url = self.model.webURL {
                StudAppHeaderActionMenu {
                    Button { OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)(url) } label: {
                        Label("feat.courseware.web.open", systemImage: "safari")
                    }
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            if self.model.ancestors.isEmpty == false {
                CoursewareBreadcrumb(nodes: self.model.ancestors) { id in Task { await self.model.open(id) } }
            }
            Text(verbatim: self.model.title)
                .font(StudAppFont.title2)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("courseware.page.title")
            if self.isStale { CoursewareStaleBanner() }
        }
    }

    private var isStale: Bool {
        if case let .loaded(_, stale) = self.model.pageState, stale { return true }
        if case let .loaded(_, stale) = self.model.treeState, stale { return true }
        return false
    }

    // MARK: - Page

    @ViewBuilder private var pageBody: some View {
        switch self.model.pageState {
        case .loading:
            StudAppLoadingIndicator(
                title: "feat.courseware.loading.message",
                a11yLabel: "feat.courseware.loading.a11y_label"
            )
            .frame(minHeight: 200)
        case let .loaded(page, _):
            CoursewarePageContentView(page: page)
            if page.isEmpty, self.model.children.isEmpty {
                self.emptyNote(page: page)
            }
        case .locked:
            CoursewareNoticeCard(
                symbol: "lock.fill",
                title: "feat.courseware.locked",
                message: self.model.unit
                    .isSequential ? "feat.courseware.sequential.note" : "feat.courseware.locked.message",
                webURL: self.model.webURL
            )
        case .task:
            CoursewareNoticeCard(
                symbol: "checklist",
                title: "feat.courseware.task.title",
                message: "feat.courseware.task.message",
                webURL: self.model.webURL
            )
        case .unavailable:
            CoursewareNoticeCard(
                symbol: "exclamationmark.circle",
                title: "feat.courseware.unavailable.title",
                message: "feat.courseware.unavailable.message",
                webURL: nil
            )
        case let .failed(failure):
            CoursewareErrorView(failure: failure) { await self.model.reload() }
        }
    }

    /// A linked page without content, or simply an empty page.
    @ViewBuilder
    private func emptyNote(page: CoursewarePage) -> some View {
        if page.isLink {
            CoursewareFallbackRow(fallback: CoursewareFallback(reason: .needsWeb, blockType: "link"), title: page.title)
        } else {
            StudAppEmptyState(
                systemImage: "doc.text",
                title: "feat.courseware.page.empty.title",
                description: "feat.courseware.page.empty.description"
            )
            .frame(minHeight: 200)
        }
    }

    // MARK: - Sub-pages and pager

    @ViewBuilder private var subPages: some View {
        let children = self.model.children
        if children.isEmpty == false {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                StudAppSectionHeading("feat.courseware.subpages.title")
                    .padding(.horizontal, Spacing.xs)
                    .accessibilityAddTraits(.isHeader)
                CoursewarePageList(nodes: children) { id in Task { await self.model.open(id) } }
            }
        }
    }

    private var pager: some View {
        CoursewarePager(
            previous: self.model.previous,
            next: self.model.next,
            onOpen: { id in Task { await self.model.open(id) } }
        )
    }
}

// MARK: - Pieces

/// Ancestors from the unit root down to the parent, each tappable.
private struct CoursewareBreadcrumb: View {
    let nodes: [CoursewareNode]
    let onOpen: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.xs) {
                ForEach(Array(self.nodes.enumerated()), id: \.element.id) { index, node in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .studAppSymbolFont(size: 10, weight: .semibold, relativeTo: .caption)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .accessibilityHidden(true)
                    }
                    Button { self.onOpen(node.id) } label: {
                        Text(verbatim: node.title)
                            .font(StudAppFont.footnote.weight(.semibold))
                            .foregroundStyle(StudAppColor.accentOnSoft)
                            .lineLimit(1)
                            .frame(minHeight: HitTarget.minimum)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("feat.courseware.breadcrumb.a11y_label"))
    }
}

/// Sub-pages of the current page, locked ones marked.
struct CoursewarePageList: View {
    let nodes: [CoursewareNode]
    let onOpen: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(self.nodes.enumerated()), id: \.element.id) { index, node in
                if index > 0 { Divider() }
                Button { self.onOpen(node.id) } label: {
                    HStack(spacing: Spacing.s) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: node.title)
                                .font(StudAppFont.body)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            if node.canVisit == false { CoursewareLockLabel() }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
                    .padding(.vertical, Spacing.xs)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, Spacing.s)
        .padding(.horizontal, Spacing.l)
        .studAppAuroraRim()
    }
}

/// Previous / next page with the target's title; also VoiceOver actions.
private struct CoursewarePager: View {
    let previous: CoursewareNode?
    let next: CoursewareNode?
    let onOpen: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Spacing.m) { self.buttons }
            VStack(spacing: Spacing.m) { self.buttons }
        }
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if let previous {
                Button { self.onOpen(previous.id) } label: {
                    Text("feat.courseware.pager.previous.action \(previous.title)")
                }
            }
            if let next {
                Button { self.onOpen(next.id) } label: { Text("feat.courseware.pager.next.action \(next.title)") }
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if let previous {
            self.button(previous, label: "feat.courseware.pager.previous", symbol: "chevron.left", id: "previous")
        }
        if let next {
            self.button(next, label: "feat.courseware.pager.next", symbol: "chevron.right", id: "next")
        }
    }

    private func button(_ node: CoursewareNode, label: LocalizedStringKey, symbol: String, id: String) -> some View {
        Button { self.onOpen(node.id) } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: symbol)
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(StudAppFont.footnote.weight(.semibold))
                    Text(verbatim: node.title)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
            .studAppAuroraRim()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("courseware.pager.\(id)")
    }
}

/// Lock, task or unavailable notice with an optional web jump.
private struct CoursewareNoticeCard: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let webURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Label {
                Text(self.title).font(StudAppFont.headline)
            } icon: {
                Image(systemName: self.symbol).accessibilityHidden(true)
            }
            .accessibilityAddTraits(.isHeader)
            Text(self.message)
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let webURL {
                CoursewareWebButton(url: webURL)
            }
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studAppAuroraRim()
    }
}

/// "Open in browser" – the default browser, never an in-app view; signed in
/// by a one-time ticket where the site offers one.
struct CoursewareWebButton: View {
    let url: URL
    var title: LocalizedStringKey = "feat.courseware.web.open"

    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin

    var body: some View {
        Button { OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)(self.url) } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "arrow.up.right.square")
                    .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                    .accessibilityHidden(true)
                Text(self.title).font(StudAppFont.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(StudAppColor.accentOnSoft)
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isLink)
        .accessibilityHint(Text("feat.courseware.web.a11y_hint"))
    }
}
