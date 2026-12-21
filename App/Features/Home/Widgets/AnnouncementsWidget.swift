//
//  AnnouncementsWidget.swift
//  App / Features / Home / Widgets
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Announcements widget for the home cover.
//
//  Layout:
//    - Header: `megaphone` icon + title "Announcements" + chevron
//    - Content: top 3 global news (`seminarId == nil`) with `unread-dot`
//      (8 pt brand) + date + title (Lato 700 when unread, otherwise 500)
//    - Empty: plain text "No announcements right now"
//

import StudIpCore
import StudIpUI
import SwiftUI

struct AnnouncementsWidget: View {
    /// Already filtered + sorted by the home VM: only *unread*
    /// announcements, newest first, capped at 3.
    let items: [Announcement]

    /// Total unread count across the whole org (not just the
    /// 3-row prefix). Drives the header overflow badge.
    let totalUnreadCount: Int

    let onTap: () -> Void

    var body: some View {
        WidgetCard(
            title: "feat.home.announcements.title",
            // Overflow badge: only when more unread items exist
            // than the row list shows. Mirrors `RecentMessagesWidget`
            // semantics so the two cards stay structurally
            // parallel.
            badge: self.totalUnreadCount > self.items.count
                ? "\(self.totalUnreadCount)"
                : nil,
            onTap: self.onTap
        ) {
            if self.items.isEmpty {
                Text("feat.home.announcements.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .padding(.vertical, Spacing.xxs)
            } else {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(self.items) { item in
                        self.row(for: item)
                    }
                }
            }
        }
    }

    private func row(for announcement: Announcement) -> some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Circle()
                .fill(StudAppColor.brand)
                .frame(width: 8, height: 8)
                .padding(.top, 6)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                // Title carries the message – the unread dot to the
                // left plus the bold topic line is what the user reads
                // first. Timestamp moves below as secondary metadata
                // (publication time matters less than what was said).
                Text(verbatim: announcement.topic)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                StudAppRelativeTimestamp(date: announcement.chdate, action: .received)
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
    }
}

#if DEBUG

    #Preview("Announcements – Loaded") {
        AnnouncementsWidget(
            items: [.previewKlausurplan, .previewVorlesungEntfaellt],
            totalUnreadCount: 2,
            onTap: {}
        )
        .padding()
    }

    #Preview("Announcements – Overflow badge") {
        AnnouncementsWidget(
            items: [.previewKlausurplan, .previewVorlesungEntfaellt, .previewKlausurplan],
            totalUnreadCount: 12,
            onTap: {}
        )
        .padding()
    }

    #Preview("Announcements – Empty") {
        AnnouncementsWidget(items: [], totalUnreadCount: 0, onTap: {})
            .padding()
    }

#endif
