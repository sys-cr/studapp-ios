//
//  ForumDiscussionView.swift
//  App / Features / Forum
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One forum discussion: its postings as a timeline of cards, each with a
//  reaction bar and a quote action, plus a reply composer pinned to the
//  bottom. Quoting fills a banner above the composer and threads the reply
//  under the quoted posting.
//
//  The rendered body comes from the server already sanitized (see
//  `ForumPosting.from`); it is shown through `SafeHtmlBodyView`, the same
//  restricted web view the announcement and message bodies use.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct ForumDiscussionView: View {
    @Bindable var viewModel: ForumDiscussionViewModel

    /// The course's web forum, for the fallback button. `nil` hides it.
    let webForumURL: URL?

    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin

    /// A pending content report, opened as a mail draft. Set from a posting's
    /// "Melden" action, consumed by the ``contentReportMail`` modifier.
    @State private var report: ContentReportRequest?
    /// The posting whose author the person is about to hide.
    @State private var authorToHide: ForumPosting?

    var body: some View {
        self.content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(StudAppColor.background)
            .contentReportMail(self.$report)
            .safeAreaInset(edge: .bottom) {
                if self.viewModel.canReply {
                    self.composer
                } else if self.viewModel.discussion.isClosed, self.viewModel.viewState != .webFallback {
                    self.closedNotice
                }
            }
            .studAppPushedNavBar(
                verbatimTitle: self.viewModel.discussion.title,
                backTitle: "feat.forum.list.title"
            )
            .task { await self.viewModel.load() }
            .refreshable { await self.viewModel.load() }
            .onDisappear { self.viewModel.keepDraft() }
            .onReceive(NotificationCenter.default.publisher(for: HiddenAuthorsStore.didChangeNotification)) { _ in
                self.viewModel.applyHiddenPeople()
            }
            .alert(
                Text(LocalizedStringKey(self.viewModel.notice?.titleKey ?? "")),
                isPresented: Binding(
                    get: { self.viewModel.notice != nil },
                    set: { if $0 == false { self.viewModel.notice = nil } }
                ),
                presenting: self.viewModel.notice
            ) { _ in
                Button("common.ok", role: .cancel) {}
            } message: { notice in
                Text(LocalizedStringKey(notice.messageKey))
            }
            .confirmationDialog(
                "feat.moderation.hide.title",
                isPresented: Binding(
                    get: { self.authorToHide != nil },
                    set: { if $0 == false { self.authorToHide = nil } }
                ),
                titleVisibility: .visible,
                presenting: self.authorToHide
            ) { posting in
                Button("feat.moderation.hide.confirm") { self.viewModel.hideAuthor(of: posting) }
                Button("common.cancel", role: .cancel) {}
            } message: { _ in
                Text("feat.moderation.hide.message")
            }
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch self.viewModel.viewState {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .loaded(postings):
            if postings.isEmpty {
                ScrollView { self.emptyState }
            } else {
                ScrollView {
                    LazyVStack(spacing: Spacing.m) {
                        ForEach(postings) { posting in
                            ForumPostingCard(
                                posting: posting,
                                authorName: self.viewModel.authorName(of: posting),
                                tallies: self.viewModel.tallies(for: posting),
                                emojis: self.viewModel.reactionEmojis,
                                canReply: self.viewModel.canReply,
                                isBusy: self.viewModel.isSending,
                                onToggle: { emoji in
                                    Task { await self.viewModel.toggleReaction(emoji, on: posting) }
                                },
                                onQuote: { self.viewModel.startQuote(posting) },
                                onReport: self.viewModel.reportRequest(for: posting).map { request in
                                    { self.report = request }
                                },
                                onHideAuthor: self.viewModel.canHideAuthor(of: posting)
                                    ? { self.authorToHide = posting } : nil
                            )
                        }
                    }
                    .padding(Spacing.l)
                }
            }
        case .webFallback:
            self.webFallbackState
        case let .error(message):
            let open = OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)
            StudAppEmptyState(
                systemImage: "wifi.exclamationmark",
                title: "feat.forum.error.title",
                description: LocalizedStringResource(String.LocalizationValue(message)),
                primaryAction: .init("feat.forum.retry") { await self.viewModel.load() },
                secondaryAction: self.webForumURL.map { url in
                    .init("feat.forum.fallback.open_web") { await open(url) }
                }
            )
        }
    }

    private var emptyState: StudAppEmptyState {
        if self.viewModel.showsOnlyHidden {
            return StudAppEmptyState(
                systemImage: "eye.slash",
                title: "feat.forum.empty.hidden.title",
                description: "feat.forum.empty.hidden.description"
            )
        }
        return StudAppEmptyState(
            systemImage: "text.bubble",
            title: "feat.forum.thread.empty.title",
            description: self.viewModel.discussion.isClosed
                ? "feat.forum.thread.empty.closed.description" : "feat.forum.thread.empty.description"
        )
    }

    /// Takes the composer's place in a closed discussion.
    private var closedNotice: some View {
        Label("feat.forum.closed.notice", systemImage: "lock.fill")
            .font(StudAppFont.footnote)
            .foregroundStyle(StudAppColor.textSecondary)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .studAppMaterialBackground(.ultraThin)
    }

    @ViewBuilder private var webFallbackState: some View {
        let open = OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)
        StudAppEmptyState(
            systemImage: "lock.shield",
            title: "feat.forum.fallback.title",
            description: "feat.forum.fallback.description",
            primaryAction: self.webForumURL.map { url in
                .init("feat.forum.fallback.open_web") { await open(url) }
            }
        )
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 0) {
            if let quote = self.viewModel.quoteTarget {
                self.quoteBanner(quote)
            }
            BlubberComposer(
                text: self.$viewModel.draft,
                placeholder: "feat.forum.composer.placeholder",
                sendTitle: "feat.forum.composer.send",
                isEnabled: self.viewModel.isSending == false
            ) {
                Task { await self.viewModel.send() }
            }
        }
    }

    /// The pending quote, shown above the composer with a clear button.
    private func quoteBanner(_ quote: ForumQuoteTarget) -> some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: "quote.opening")
                .foregroundStyle(StudAppColor.accent)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("feat.forum.quote.replying_to \(quote.authorName)")
                    .font(StudAppFont.footnote.weight(.semibold))
                    .foregroundStyle(StudAppColor.accentOnSoft)
                Text(verbatim: quote.plainText)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button {
                self.viewModel.clearQuote()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(StudAppColor.textSecondary)
                    .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("feat.forum.quote.clear")
        }
        .padding(Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudAppColor.accentSoft, in: RoundedRectangle(cornerRadius: Radius.card))
        .padding(.horizontal, Spacing.m)
        .padding(.bottom, Spacing.xs)
    }
}

// MARK: - Posting card

/// One posting: author, date, body, reaction bar and a quote action.
private struct ForumPostingCard: View {
    let posting: ForumPosting
    let authorName: String
    let tallies: [ForumReactionTally]
    let emojis: [String]
    let canReply: Bool
    /// A reply or reaction is on its way; the next reaction has to wait.
    let isBusy: Bool
    let onToggle: (String) -> Void
    let onQuote: () -> Void
    /// `nil` hides the report entry (e.g. the user's own posting).
    let onReport: (() -> Void)?
    /// `nil` hides the entry (own and anonymous postings).
    let onHideAuthor: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Text(verbatim: self.authorName)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                StudAppRelativeTimestamp(date: self.posting.mkdate, action: .received)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }

            SafeHtmlBodyView(html: self.posting.bodyHtml)

            self.reactionBar
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))
        .contextMenu { self.contextActions }
        .accessibilityActions { self.contextActions }
    }

    /// Reactions left, quote right; two rows where one is too narrow.
    private var reactionBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.s) {
                self.reactions.disabled(self.isBusy)
                Spacer(minLength: 0)
                self.quoteButton
            }
            VStack(alignment: .leading, spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.s) { self.reactions }.disabled(self.isBusy)
                }
                self.quoteButton
            }
        }
    }

    private var reactions: some View {
        Group {
            ForEach(self.tallies) { tally in
                Button {
                    self.onToggle(tally.emoji)
                } label: {
                    HStack(spacing: Spacing.xxs) {
                        Text(verbatim: tally.emoji)
                        Text(verbatim: "\(tally.count)")
                            .font(StudAppFont.footnote.weight(.semibold))
                    }
                    .padding(.horizontal, Spacing.s)
                    .padding(.vertical, Spacing.xxs)
                    .background(
                        tally.mine ? StudAppColor.accentSoft : StudAppColor.backgroundTertiary,
                        in: Capsule()
                    )
                    .foregroundStyle(tally.mine ? StudAppColor.accentOnSoft : Color.primary)
                    .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    tally.mine ? "feat.forum.reaction.remove \(tally.emoji)"
                        : "feat.forum.reaction.add \(tally.emoji)"
                )
                .accessibilityValue(Text("feat.forum.reaction.count.a11y \(tally.count)"))
                .accessibilityAddTraits(tally.mine ? .isSelected : [])
            }

            Menu {
                ForEach(self.emojis, id: \.self) { emoji in
                    Button {
                        self.onToggle(emoji)
                    } label: {
                        Text(verbatim: emoji)
                    }
                }
            } label: {
                Image(systemName: "face.smiling")
                    .font(StudAppFont.footnote)
                    .padding(.horizontal, Spacing.s)
                    .padding(.vertical, Spacing.xxs)
                    .background(StudAppColor.backgroundTertiary, in: Capsule())
                    .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("feat.forum.reaction.pick")
        }
    }

    @ViewBuilder private var quoteButton: some View {
        if self.canReply {
            Button {
                self.onQuote()
            } label: {
                Label("feat.forum.quote.action", systemImage: "quote.opening")
                    .font(StudAppFont.footnote)
                    .labelStyle(.titleAndIcon)
                    .frame(minHeight: HitTarget.minimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(StudAppColor.accentOnSoft)
        }
    }

    /// Long-press / accessibility actions on a posting. Reporting and hiding
    /// live here, not as visible buttons, matching Blubber.
    @ViewBuilder private var contextActions: some View {
        if self.canReply {
            Button("feat.forum.quote.action", systemImage: "quote.opening") { self.onQuote() }
        }
        if let onReport = self.onReport {
            Button("feat.forum.report", systemImage: "exclamationmark.bubble", action: onReport)
        }
        if let onHideAuthor = self.onHideAuthor {
            Button("feat.forum.hide_author", systemImage: "eye.slash", action: onHideAuthor)
        }
    }
}
