//
//  LecturerAnnouncementEditing.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Value types for editing an existing course announcement.
//
//  Stud.IP 6.2 (`Routes\News\NewsUpdate`) takes a sparse document: `title`
//  and `content` may be left out and then keep their stored value, but
//  `publication-start` and `publication-end` are required on every PATCH.
//  The server stores the start at midnight of the sent day and the end at
//  midnight *after* the sent day (`modify('tomorrow')`). Sending back the
//  end it returned would therefore push the expiry a day further on every
//  save; the unchanged end goes back as "one second before the stored end",
//  in the offset the server used, which lands on the same midnight again.
//

import Foundation

/// An announcement as the server stores it, fetched for editing.
public struct EditableAnnouncement: Sendable, Equatable {
    /// Stud.IP news ID.
    public let id: String
    /// Stored title.
    public let title: String
    /// Stored content, unprocessed: plain text (Stud.IP markup) or HTML
    /// behind Stud.IP's `<!--HTML-->` marker.
    public let content: String
    /// `publication-start` exactly as the server sent it.
    public let publicationStart: String
    /// `publication-end` exactly as the server sent it.
    public let publicationEnd: String

    /// Creates an editable announcement from the stored values.
    public init(id: String, title: String, content: String, publicationStart: String, publicationEnd: String) {
        self.id = id
        self.title = title
        self.content = content
        self.publicationStart = publicationStart
        self.publicationEnd = publicationEnd
    }

    /// `true` when the content is HTML (written in the web editor). The
    /// app edits plain text, so changing the text drops the formatting.
    public var isRichText: Bool {
        AnnouncementEditText.hasHtmlMarker(self.content)
    }

    /// The text the composer starts with: plain content as stored, HTML
    /// content reduced to its text with paragraphs kept.
    public var editableText: String {
        self.isRichText ? AnnouncementEditText.plainText(fromHtml: self.content) : self.content
    }

    /// Last day the announcement is visible: the day before the stored
    /// end, which Stud.IP keeps at the midnight after that day.
    public var lastVisibleDay: Date? {
        AnnouncementEditText.parse(self.publicationEnd).map { $0.addingTimeInterval(-1) }
    }
}

/// What a lecturer changed on an announcement. `nil` fields stay as stored.
public struct LecturerAnnouncementUpdate: Sendable, Equatable {
    /// The announcement as it was loaded for editing.
    public let original: EditableAnnouncement
    /// Course the edit was started from; the cache keeps it as assignment.
    public let courseId: String
    /// Organization the course belongs to.
    public let orgId: String
    /// New title, or `nil` to keep the stored one.
    public let title: String?
    /// New plain-text body, or `nil` to keep the stored content untouched
    /// (and with it any formatting from the web editor).
    public let body: String?
    /// New last visible day, or `nil` to keep the stored end.
    public let lastVisibleDay: Date?

    /// Creates an update.
    public init(
        original: EditableAnnouncement,
        courseId: String,
        orgId: String,
        title: String?,
        body: String?,
        lastVisibleDay: Date?
    ) {
        self.original = original
        self.courseId = courseId
        self.orgId = orgId
        self.title = title
        self.body = body
        self.lastVisibleDay = lastVisibleDay
    }

    /// The JSON:API attributes of the PATCH: only what changed, plus the
    /// two dates Stud.IP requires every time.
    public var attributes: [String: AnyJsonApiValue] {
        var attributes: [String: AnyJsonApiValue] = [
            "publication-start": .string(self.original.publicationStart),
            "publication-end": .string(self.publicationEnd)
        ]
        if let title { attributes["title"] = .string(title) }
        if let body { attributes["content"] = .string(body) }
        return attributes
    }

    private var publicationEnd: String {
        if let lastVisibleDay {
            return AnnouncementEditText.format(lastVisibleDay, in: .current)
        }
        return AnnouncementEditText.shifted(self.original.publicationEnd, by: -1)
            ?? self.original.publicationEnd
    }
}

/// Text and timestamp helpers for announcement editing.
enum AnnouncementEditText {
    /// Stud.IP's `Markup::HTML_MARKER_REGEXP`: HTML content starts with
    /// `<!--HTML…-->`; everything else is plain text.
    static func hasHtmlMarker(_ content: String) -> Bool {
        content.range(of: #"^\s*<!--\s*HTML.*?-->"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Text of sanitized HTML with line and paragraph breaks kept.
    static func plainText(fromHtml html: String) -> String {
        var text = HtmlBodySanitizer.sanitize(html)
        let breaks = [#"<br\s*/?>"#, #"</(p|div|li|h[1-6]|blockquote|tr)>"#]
        for pattern in breaks {
            text = text.replacingOccurrences(
                of: pattern, with: "\n", options: [.regularExpression, .caseInsensitive]
            )
        }
        text = text.replacingOccurrences(of: "<[^<>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&#039;": "'"]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parse(_ timestamp: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: timestamp)
    }

    static func format(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    /// `timestamp` moved by `seconds`, written in the timestamp's own UTC
    /// offset so the server reads the same calendar day.
    static func shifted(_ timestamp: String, by seconds: TimeInterval) -> String? {
        guard let date = parse(timestamp), let zone = offsetZone(of: timestamp) else { return nil }
        return self.format(date.addingTimeInterval(seconds), in: zone)
    }

    /// Fixed-offset zone from a trailing `Z` or `±hh:mm`.
    private static func offsetZone(of timestamp: String) -> TimeZone? {
        if timestamp.hasSuffix("Z") { return TimeZone(secondsFromGMT: 0) }
        let suffix = timestamp.suffix(6)
        guard suffix.count == 6, let sign = suffix.first, sign == "+" || sign == "-" else { return nil }
        let parts = suffix.dropFirst().split(separator: ":")
        guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else { return nil }
        let seconds = (hours * 3_600 + minutes * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }
}
