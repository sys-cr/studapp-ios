// BlubberTestSupport.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Factories shared by the Blubber unit tests. No shared mutable state.

import Foundation
@testable import StudIpCore

enum BlubberFixtures {
    static let orgId = "demo"
    static let threadId = "thread-1"
    static let me = "user-me"
    static let other = "user-other"

    /// 2026-09-19T10:00:00Z – a fixed "now" so tests never touch the clock.
    static let now = Date(timeIntervalSince1970: 1_789_812_000)

    static func at(_ secondsBeforeNow: TimeInterval) -> Date {
        self.now.addingTimeInterval(-secondsBeforeNow)
    }

    static func comment(
        _ id: String,
        mkdate: Date,
        chdate: Date? = nil,
        author: String = other,
        body: String = "Hallo"
    ) -> BlubberComment {
        BlubberComment(
            id: id,
            orgId: self.orgId,
            threadId: self.threadId,
            authorId: author,
            authorName: nil,
            bodyHtml: body,
            bodyPlain: body,
            contentRaw: body,
            isWritable: author == self.me,
            mkdate: mkdate,
            chdate: chdate ?? mkdate
        )
    }

    /// `count` comments, one per minute, the newest `secondsBeforeNow` ago.
    static func series(_ count: Int, newestAgo: TimeInterval = 60, prefix: String = "c") -> [BlubberComment] {
        (0 ..< count).map { index in
            self.comment("\(prefix)\(count - index)", mkdate: self.at(newestAgo + Double(index) * 60))
        }
    }

    static func organization(
        features: Set<String> = ["courses", "messages"],
        pollIntervals: OrganizationPollIntervals? = nil
    ) -> Organization {
        // swiftlint:disable force_unwrapping
        Organization(
            id: "demo",
            title: "Demo",
            shortTitle: "demo",
            jsonApiBaseUrl: URL(string: "https://hs.example/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://hs.example/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://hs.example/dispatch.php/api/oauth2/token")!,
            oauth2ClientId: "1",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2.6",
            features: features,
            pollIntervals: pollIntervals
        )
        // swiftlint:enable force_unwrapping
    }

    static func outboxItem(
        _ id: String = "local-1",
        content: String = "Neue Nachricht",
        createdAt: Date = now,
        attempt: Int = 0,
        state: BlubberOutboxItem.State = .pending(nextAttemptAt: now)
    ) -> BlubberOutboxItem {
        BlubberOutboxItem(
            id: id,
            orgId: self.orgId,
            threadId: self.threadId,
            authorId: self.me,
            content: content,
            createdAt: createdAt,
            attempt: attempt,
            state: state
        )
    }
}
