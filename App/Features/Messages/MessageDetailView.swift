//
//  MessageDetailView.swift
//  App / Features / Messages
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Detail view of a Stud.IP message.
//
//  The body is rendered by ``SafeHtmlBodyView`` (WKWebView with JS
//  disabled + CSP `default-src 'none'`). Sanitization in
//  ``HtmlBodySanitizer`` is the first, the WKWebView setup the
//  second line of defense.
//
//  On first appearance ``MessagesViewModel/markAsRead(_:)`` is called
//  – optimistic local update + `PATCH /messages/{id}` in the
//  background.
//
//  Layout:
//    - Unified nav bar with leading back button + empty title
//      (subject is hero in the body, matches the push-detail pattern
//      in `StudAppContent` previews).
//    - Subject, sender and time as a hero card on the brand-tinted body.
//    - Reply + Forward as stacked FABs in the bottom-right corner.
//      The 56-pt brand reply FAB mirrors the compose FAB on the
//      messages list – same shape, same place, same weight – so that
//      "primary action of this screen" reads consistently across the
//      tab. Forward sits above as a smaller secondary FAB.
//
//  Accessibility:
//    - Subject as `accessibilityHeading(.h1)`
//    - Date is its own element for VoiceOver navigation
//    - Body scrollable, font dynamic
//    - Each FAB carries its own a11y label
//

import StudIpCore
import StudIpUI
import SwiftUI

struct MessageDetailView: View {
    @Environment(\.dismiss) private var dismiss

    let message: Message

    /// Optional because preview inits without a VM can be used in
    /// previews.
    let viewModel: MessagesViewModel?

    /// When non-`nil`, a Reply FAB appears in the bottom-right corner
    /// that opens the composer sheet (reply prefilled). `nil` for
    /// preview inits / read-only previews.
    var onReply: (() -> Void)?

    /// When non-`nil`, a Forward FAB appears above the Reply FAB and
    /// opens the composer sheet with the original subject/body
    /// prefilled. Independent of `onReply` – a message can be
    /// forwardable but not replyable (e.g. system-sent announcements
    /// without a sender).
    /// Carries the **rendered** message (live body if loaded) so the
    /// forward composer can quote the original body – which is never
    /// cached and only available after the live fetch here.
    var onForward: ((Message) -> Void)?

    /// Mail draft to the institution's support, else to the app's; `nil`
    /// hides "Report" (own message, or the recipient is not loaded yet).
    var reportRequest: ContentReportRequest?

    /// Hides the sender's messages on this device; `nil` for own
    /// messages and system messages without a sender.
    var onHideSender: (() -> Void)?

    @State private var report: ContentReportRequest?
    @State private var confirmingHide = false

    /// `true` when the Reply FAB makes sense – the caller supplied an
    /// `onReply` closure **and** the message has a sender other than the
    /// user; replying to oneself makes no semantic sense.
    private var canReply: Bool {
        guard self.onReply != nil else { return false }
        return self.viewModel?.canReply(to: self.message) ?? (self.message.senderId?.isEmpty == false)
    }

    /// `true` when the Forward FAB makes sense – only requires the
    /// caller's closure; forwarding has no sender constraint.
    private var canForward: Bool {
        self.onForward != nil
    }

    /// Live-fetched body. Message bodies are never cached locally (privacy:
    /// data minimisation), so the body arrives empty from the list and is
    /// pulled on demand here. `nil` until the live fetch completes.
    @State private var liveMessage: Message?

    /// `true` once a live body fetch has failed, so we can show an error
    /// instead of an endless spinner.
    @State private var bodyLoadFailed = false

    /// The message whose body we render: the live-fetched copy if present,
    /// otherwise the passed-in one (already carries a body in previews /
    /// previews, where no live fetch runs).
    private var renderedMessage: Message {
        self.liveMessage ?? self.message
    }

    /// Whether we still need to fetch the body live – only when the
    /// passed-in message has an empty body (the normal app path) and no
    /// live copy has arrived yet.
    private var needsLiveBody: Bool {
        self.message.bodyHtml.isEmpty && self.message.bodyPlain.isEmpty && self.liveMessage == nil
    }

    var body: some View {
        StudAppContent(
            title: "feat.messages.detail.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "tab.messages.title",
                    a11yLabel: "feat.messages.detail.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            trailing: { self.moderationMenu }
        ) {
            self.hero
            self.bodySection
        }
        .overlay(alignment: .bottomTrailing) {
            self.actionFABs
                .padding(.trailing, Spacing.l)
                .padding(.bottom, Spacing.s)
        }
        .contentReportMail(self.$report)
        .confirmationDialog(
            "feat.moderation.hide.title",
            isPresented: self.$confirmingHide,
            titleVisibility: .visible,
            actions: {
                Button("feat.moderation.hide.confirm") {
                    self.onHideSender?()
                    self.dismiss()
                }
                Button("common.cancel", role: .cancel) {}
            },
            message: { Text("feat.moderation.hide.message") }
        )
        .task {
            // Side by side: the text does not wait for the read mark.
            async let read: Void? = self.viewModel?.markAsRead(self.message)
            await self.loadBodyIfNeeded()
            _ = await read
        }
    }

    private func loadBodyIfNeeded() async {
        guard self.needsLiveBody, let viewModel else { return }
        self.bodyLoadFailed = false
        if let full = await viewModel.fetchBody(for: self.message) {
            self.liveMessage = full
        } else {
            self.bodyLoadFailed = true
        }
    }

    // MARK: - Report, hide

    @ViewBuilder
    private var moderationMenu: some View {
        if self.reportRequest != nil || self.onHideSender != nil {
            StudAppHeaderActionMenu {
                if let reportRequest {
                    Button {
                        self.report = reportRequest
                    } label: {
                        Label("feat.messages.detail.report", systemImage: "exclamationmark.bubble")
                    }
                }
                if self.onHideSender != nil {
                    Button {
                        self.confirmingHide = true
                    } label: {
                        Label("feat.messages.detail.hide_sender", systemImage: "eye.slash")
                    }
                }
            }
        }
    }

    // MARK: - Hero (subject + metadata)

    private var hero: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(verbatim: self.message.subject)
                .font(StudAppFont.title2)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            if let senderName = self.senderName {
                self.senderRow(senderName)
            }

            self.metadataRow

            Divider()
                .padding(.top, Spacing.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Sender of someone else's message; `nil` for the user's own and for
    /// messages without a known name.
    private var senderName: String? {
        guard self.viewModel?.isForeign(self.message) ?? true,
              let name = self.message.senderName, name.isEmpty == false else {
            return nil
        }
        return name
    }

    private func senderRow(_ name: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Image(systemName: "person")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)

            Text(verbatim: name)
                .font(StudAppFont.subheadline)
                .foregroundStyle(.primary)

            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("feat.messages.detail.sender.a11y_label \(name)"))
    }

    private var metadataRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Image(systemName: "clock")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)

            // Custom relative-time buckets instead of the system `.date`.
            // The detail view doesn't know (without extra plumbing)
            // whether the message was sent by the current user;
            // `received` is the more common reading (the detail view is
            // mostly used for inbox mail) and only differs from `sent`
            // in the `< 1 min` bucket verb. From the 15-min bucket
            // onwards there is no difference.
            StudAppRelativeTimestamp(date: self.message.mkdate, action: .received)
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)

            Spacer()
        }
    }

    // MARK: - Body

    @ViewBuilder
    private var bodySection: some View {
        if self.needsLiveBody {
            if self.bodyLoadFailed {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("feat.messages.detail.body.error")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                    StudAppPrimaryButton("feat.messages.error.retry", icon: "arrow.clockwise", size: .compact) {
                        await self.loadBodyIfNeeded()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Spacing.m)
            } else {
                StudAppLoadingIndicator(
                    title: "feat.messages.detail.body.loading",
                    a11yLabel: "feat.messages.detail.body.loading"
                )
                .padding(.top, Spacing.m)
            }
        } else {
            self.htmlBody(of: self.renderedMessage)
        }
    }

    private func htmlBody(of message: Message) -> some View {
        SafeHtmlBodyView(html: message.bodyHtml)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Text("feat.messages.detail.body.a11y_label"))
            .accessibilityValue(Text(verbatim: message.bodyPlain))
    }

    // MARK: - Action FABs

    /// Stacks Forward above Reply with a single spacing token between
    /// them – Reply is the primary action and sits closest to the
    /// thumb, Forward is the secondary action above it.
    private var actionFABs: some View {
        VStack(alignment: .trailing, spacing: Spacing.s) {
            if self.canForward, let onForward {
                // Without the body the forwarded mail would quote nothing.
                self.forwardFAB { onForward(self.renderedMessage) }
                    .disabled(self.needsLiveBody)
                    .opacity(self.needsLiveBody ? 0.4 : 1)
            }
            if self.canReply, let onReply {
                self.replyFAB(action: onReply)
            }
        }
    }

    /// Primary FAB – same look as the compose FAB on the messages
    /// list (56-pt brand circle, white icon, soft shadow). Required
    /// for visual consistency: opening a message and tapping reply
    /// should feel like the same gesture as opening the inbox and
    /// tapping compose.
    private func replyFAB(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(StudAppColor.brand)
                    .frame(width: 56, height: 56)
                Image(systemName: "arrowshape.turn.up.left")
                    .studAppSymbolFont(size: 22, weight: .semibold, relativeTo: .title2)
                    .foregroundStyle(.white)
            }
            .shadow(color: .black.opacity(0.18), radius: 6, x: 0, y: 3)
        }
        .accessibilityLabel(Text("feat.messages.detail.reply.a11y_label"))
    }

    /// Secondary FAB – smaller (48 pt), liquid-glass material instead
    /// of brand fill, so it reads as a supporting action under the
    /// primary Reply FAB without competing for attention.
    private func forwardFAB(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Color.clear
                    .studAppMaterialBackground(.thin, in: Circle())
                    .frame(width: 48, height: 48)
                Circle()
                    .strokeBorder(StudAppColor.brand.opacity(0.30), lineWidth: 0.5)
                    .frame(width: 48, height: 48)
                Image(systemName: "arrowshape.turn.up.right")
                    .studAppSymbolFont(size: 19, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(StudAppColor.brand)
            }
            .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 2)
        }
        .accessibilityLabel(Text("feat.messages.detail.forward.a11y_label"))
    }
}
