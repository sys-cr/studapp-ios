//
// BlubberMessageBubble.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// One chat message. Own messages sit right on the accent tint, others
// left on the secondary surface. The delivery state is icon **and**
// text, never colour alone; a failed message keeps its actions inline.
//

import SwiftUI

/// Delivery state shown on an own message.
public enum BlubberSendState: Equatable, Sendable {
    /// Confirmed by the server.
    case sent
    /// Queued or in flight.
    case sending
    /// At least one attempt got no answer; the app tries again by itself.
    case waiting
    /// Rejected for good; the user decides.
    case failed
}

/// Localised labels a bubble needs; the app passes its catalogue keys.
public struct BlubberBubbleLabels {
    /// Shown while a message is queued or in flight.
    public let sending: LocalizedStringKey
    /// Shown while a message waits for the next attempt.
    public let waiting: LocalizedStringKey
    /// Shown when the server rejected the message for good.
    public let failed: LocalizedStringKey
    /// Action that queues a failed message again.
    public let retry: LocalizedStringKey
    /// Action that drops a failed message.
    public let discard: LocalizedStringKey
    /// Context action on an own message.
    public let edit: LocalizedStringKey
    /// Destructive context action on an own message.
    public let delete: LocalizedStringKey
    /// Context action on someone else's message: tell the institution.
    public let report: LocalizedStringKey
    /// Context action on someone else's message: stop showing the author.
    public let hideAuthor: LocalizedStringKey

    /// Creates the label set.
    public init(
        sending: LocalizedStringKey,
        failed: LocalizedStringKey,
        retry: LocalizedStringKey,
        discard: LocalizedStringKey,
        waiting: LocalizedStringKey = "feat.blubber.bubble.state.waiting",
        edit: LocalizedStringKey = "feat.blubber.bubble.action.edit",
        delete: LocalizedStringKey = "feat.blubber.bubble.action.delete",
        report: LocalizedStringKey = "feat.blubber.bubble.action.report",
        hideAuthor: LocalizedStringKey = "feat.blubber.bubble.action.hide_author"
    ) {
        self.sending = sending
        self.failed = failed
        self.waiting = waiting
        self.retry = retry
        self.discard = discard
        self.edit = edit
        self.delete = delete
        self.report = report
        self.hideAuthor = hideAuthor
    }

    /// Keys from the app's string catalogue.
    public static let catalogue = BlubberBubbleLabels(
        sending: "feat.blubber.bubble.state.sending",
        failed: "feat.blubber.bubble.state.failed",
        retry: "feat.blubber.bubble.action.retry",
        discard: "feat.blubber.bubble.action.discard"
    )
}

/// A single message bubble.
public struct BlubberMessageBubble: View {
    private let authorName: String?
    private let text: AttributedString
    private let timestamp: Date
    private let isOwn: Bool
    private let sendState: BlubberSendState
    private let labels: BlubberBubbleLabels
    private let onRetry: (() -> Void)?
    private let onDiscard: (() -> Void)?
    private let onEdit: (() -> Void)?
    private let onDelete: (() -> Void)?
    private let onReport: (() -> Void)?
    private let onHideAuthor: (() -> Void)?
    private let avatar: AnyView?
    private let media: AnyView?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates a bubble.
    public init(
        authorName: String?,
        body: AttributedString,
        timestamp: Date,
        isOwn: Bool,
        sendState: BlubberSendState = .sent,
        labels: BlubberBubbleLabels = .catalogue,
        onRetry: (() -> Void)? = nil,
        onDiscard: (() -> Void)? = nil,
        onEdit: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onReport: (() -> Void)? = nil,
        onHideAuthor: (() -> Void)? = nil,
        avatar: AnyView? = nil,
        media: AnyView? = nil
    ) {
        self.authorName = authorName
        self.text = body
        self.timestamp = timestamp
        self.isOwn = isOwn
        self.sendState = sendState
        self.labels = labels
        self.onRetry = onRetry
        self.onDiscard = onDiscard
        self.onEdit = onEdit
        self.onDelete = onDelete
        self.onReport = onReport
        self.onHideAuthor = onHideAuthor
        self.avatar = avatar
        self.media = media
    }

    /// The rendered view.
    public var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.s) {
            if self.isOwn { Spacer(minLength: Spacing.xxl) }
            // The initials would shrink to an ellipsis in their circle at
            // accessibility sizes; the author's name sits above the bubble
            // anyway, so the avatar steps aside there.
            if self.isOwn == false, self.dynamicTypeSize.isAccessibilitySize == false, let avatar { avatar }
            VStack(alignment: self.isOwn ? .trailing : .leading, spacing: Spacing.xs) {
                if let authorName, self.isOwn == false {
                    Text(authorName)
                        .font(StudAppFont.caption.weight(.semibold))
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                if self.text.characters.isEmpty == false {
                    Text(self.text)
                        .font(StudAppFont.body)
                        .textSelection(.enabled)
                        .padding(.horizontal, Spacing.m)
                        .padding(.vertical, Spacing.s)
                        .background(self.surface, in: RoundedRectangle(cornerRadius: Radius.card))
                        .foregroundStyle(self.isOwn ? Color.white : Color.primary)
                }
                if let media { media }
                self.footer
            }
            if self.isOwn == false { Spacer(minLength: Spacing.xxl) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(self.accessibilityText)
        .contextMenu { self.contextActions }
        // The bubble is one combined element, so VoiceOver reaches the
        // context menu's actions through the actions rotor as well.
        .accessibilityActions { self.contextActions }
    }

    /// Edit and delete for the user's own, confirmed messages; report and
    /// hide for everyone else's.
    @ViewBuilder private var contextActions: some View {
        if let onEdit { Button(self.labels.edit, systemImage: "pencil", action: onEdit) }
        if let onDelete { Button(self.labels.delete, systemImage: "trash", role: .destructive, action: onDelete) }
        if let onReport { Button(self.labels.report, systemImage: "exclamationmark.bubble", action: onReport) }
        if let onHideAuthor { Button(self.labels.hideAuthor, systemImage: "eye.slash", action: onHideAuthor) }
    }

    private var surface: Color {
        guard self.isOwn else { return StudAppColor.backgroundSecondary }
        return StudAppColor.accent
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: Spacing.xs) {
            // A date-styled `Text` renders through a system view that does
            // not follow the type size; the formatted string does.
            Text(self.timestamp.formatted(date: .omitted, time: .shortened))
                .font(StudAppFont.caption)
                .foregroundStyle(StudAppColor.textSecondary)
            if self.isOwn, self.sendState != .sent { self.stateBadge }
        }
        if self.sendState == .failed || self.sendState == .waiting { self.failureActions }
    }

    private var stateBadge: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: self.sendState == .failed ? "exclamationmark.circle.fill" : "clock")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(self.stateLabel)
        }
        .font(StudAppFont.caption.weight(.semibold))
        .foregroundStyle(self.sendState == .failed ? StudAppColor.dangerOnSurface : StudAppColor.textSecondary)
    }

    private var stateLabel: LocalizedStringKey {
        switch self.sendState {
        case .failed: self.labels.failed
        case .waiting: self.labels.waiting
        case .sending, .sent: self.labels.sending
        }
    }

    private var failureActions: some View {
        HStack(spacing: Spacing.m) {
            if let onRetry {
                Button(self.labels.retry, systemImage: "arrow.clockwise", action: onRetry)
            }
            if let onDiscard {
                // The bordered style takes both its wash and its lettering from
                // the tint, so the shade has to carry as text, not as an area.
                Button(self.labels.discard, systemImage: "trash", role: .destructive, action: onDiscard)
                    .tint(StudAppColor.dangerOnSurface)
            }
        }
        .font(StudAppFont.footnote.weight(.semibold))
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private var accessibilityText: Text {
        var parts: [Text] = []
        if let authorName { parts.append(Text(authorName)) }
        parts.append(Text(String(self.text.characters)))
        parts.append(Text(self.timestamp, style: .time))
        if self.isOwn, self.sendState == .sending { parts.append(Text(self.labels.sending)) }
        if self.isOwn, self.sendState == .failed { parts.append(Text(self.labels.failed)) }
        return parts.dropFirst().reduce(parts[0]) { $0 + Text(", ") + $1 }
    }
}
