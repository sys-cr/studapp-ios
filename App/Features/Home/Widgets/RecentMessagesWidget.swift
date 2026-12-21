//
//  RecentMessagesWidget.swift
//  App / Features / Home / Widgets
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Home cover widget "Recent messages".
//
//  Layout analogous to ``RecentFilesWidget`` and ``AnnouncementsWidget``:
//    - WidgetCard with Stud.IP mail icon + title + badge with unread
//      count + chevron (card tap -> switch to messages tab).
//    - At most 5 unread messages, newest first.
//    - Per-row tap -> cross-tab push directly into the
//      ``MessageDetailView`` (`onSelectMessage` callback).
//    - Empty state: subtle hint "No unread messages".
//
//  Constraints:
//    - Hit targets >= 44 pt, VoiceOver with sender + subject.
//    - Works on 375 pt.
//    - All strings via `Localizable.xcstrings`.
//    - Status not conveyed by color alone (subject is bold).
//

import StudIpCore
import StudIpUI
import SwiftUI

struct RecentMessagesWidget: View {
    /// Already filtered and sorted list – the caller (home VM)
    /// delivers at most **3** unread messages, mkdate descending.
    /// The widget renders them unchanged.
    let messages: [Message]

    /// Total unread count across the whole inbox (not just the
    /// 3-row prefix above). Drives the header badge – visible only
    /// when there's overflow the row list can't show on its own.
    let totalUnreadCount: Int

    /// Tap on the card header / the whole card -> switch to the
    /// messages tab (inbox).
    let onTap: () -> Void

    /// Tap on a single row -> switch to the tab AND detail push of
    /// that message.
    let onSelectMessage: (Message) -> Void

    var body: some View {
        WidgetCard(
            title: "feat.home.recent_messages.title",
            // Badge only when the row list can't show every unread
            // entry: it shows the total unread count when there are
            // more than three.
            badge: self.totalUnreadCount > self.messages.count
                ? "\(self.totalUnreadCount)"
                : nil,
            onTap: self.onTap
        ) {
            if self.messages.isEmpty {
                Text("feat.home.recent_messages.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .padding(.vertical, Spacing.xxs)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(self.messages.enumerated()), id: \.element.id) { index, message in
                        Button {
                            self.onSelectMessage(message)
                        } label: {
                            self.row(for: message)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("feat.home.recent_messages.row.a11y_hint"))

                        if index < self.messages.count - 1 {
                            Divider()
                                .padding(.leading, Spacing.s)
                        }
                    }
                }
            }
        }
    }

    private func row(for message: Message) -> some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            // Unread dot – analogous to ``MessageListRow``. The subject
            // is bold anyway, so the dot is redundant but consistent
            // with the tab styling.
            Circle()
                .fill(StudAppColor.brand)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: message.subject)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !message.bodyPlain.isEmpty { // reason: logical NOT on Bool
                    Text(verbatim: message.bodyPlain)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(1)
                }

                StudAppRelativeTimestamp(date: message.mkdate, action: .received)
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
        .frame(minHeight: HitTarget.minimum)
        .padding(.vertical, Spacing.xxs)
        .contentShape(Rectangle())
    }
}

#if DEBUG
    #Preview("RecentMessages – Loaded") {
        RecentMessagesWidget(
            messages: [
                Message(
                    id: "m1",
                    orgId: "dev",
                    subject: "Klausurplan veröffentlicht",
                    bodyHtml: "",
                    bodyPlain: "Der Klausurplan ist online.",
                    senderId: "u-1",
                    isRead: false,
                    mkdate: Date(timeIntervalSinceNow: -3_600),
                    chdate: Date(timeIntervalSinceNow: -3_600)
                ),
                Message(
                    id: "m2",
                    orgId: "dev",
                    subject: "Raumänderung Vorlesung",
                    bodyHtml: "",
                    bodyPlain: "Vorlesung morgen in HS 2.",
                    senderId: "u-2",
                    isRead: false,
                    mkdate: Date(timeIntervalSinceNow: -7_200),
                    chdate: Date(timeIntervalSinceNow: -7_200)
                )
            ],
            totalUnreadCount: 2,
            onTap: {},
            onSelectMessage: { _ in }
        )
        .padding()
    }

    #Preview("RecentMessages – Empty") {
        RecentMessagesWidget(
            messages: [],
            totalUnreadCount: 0,
            onTap: {},
            onSelectMessage: { _ in }
        )
        .padding()
    }
#endif
