//
//  ICalendarDocument.swift
//  StudIpCore / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import Foundation

/// Builds an iCalendar document from a list of events.
///
/// This is the one-off snapshot export: a file the user hands to whichever
/// calendar app they like. The always-in-sync path is the subscription, which
/// carries a personal feed URL and is a different thing entirely - a snapshot
/// cannot go stale on the server, and it cannot leak a key either.
public enum ICalendarDocument {
    /// The whole document, with CRLF line endings as the format requires.
    ///
    /// - Parameters:
    ///   - events: Events to write, in the order they should appear.
    ///   - generatedAt: Creation time of the snapshot, written as `DTSTAMP`
    ///     (RFC 5545 requires it on every event).
    ///   - courseNumberLabel: Renders the localised "course number" line; the
    ///     number opens the description rather than the title, so a calendar
    ///     app shows a readable name.
    public static func build(
        events: [Event],
        generatedAt: Date = Date(),
        courseNumberLabel: (String) -> String = { $0 }
    ) -> String {
        var lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//de.studapp2.open//iOS//EN"
        ]
        for event in events {
            lines.append("BEGIN:VEVENT")
            // UID is a TEXT value like any other: an id with `;` or `,` would
            // otherwise end the value early and collide with another event.
            lines.append("UID:\(self.escape(event.id))@studapp2")
            lines.append("DTSTAMP:\(self.stamp(generatedAt))")
            lines.append("DTSTART:\(self.stamp(event.start))")
            // An end at or before the start is invalid; without DTEND the
            // entry ends when it starts.
            if event.end > event.start { lines.append("DTEND:\(self.stamp(event.end))") }
            lines.append("SUMMARY:\(self.escape(EventTitleCleaner.clean(event.title)))")
            let description = [
                EventTitleCleaner.courseCode(event.title).map(courseNumberLabel),
                event.descriptionPlain
            ]
            .compactMap(\.self).filter { $0.isEmpty == false }
            if description.isEmpty == false {
                lines.append("DESCRIPTION:\(self.escape(description.joined(separator: "\n")))")
            }
            let categories = event.categories.filter { $0.isEmpty == false }
            if categories.isEmpty == false {
                lines.append("CATEGORIES:\(categories.map(self.escape).joined(separator: ","))")
            }
            if let location = event.location, location.isEmpty == false {
                lines.append("LOCATION:\(self.escape(location))")
            }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.map(self.fold).joined(separator: "\r\n") + "\r\n"
    }

    /// Longest content line in octets, line break excluded (RFC 5545 §3.1).
    static let maxLineOctets = 75

    /// Folds `line` into chunks of at most ``maxLineOctets`` UTF-8 octets;
    /// every continuation starts with one space, which an importer removes
    /// together with the preceding CRLF. A character is never split across
    /// two lines – its octets stay together, as the RFC requires.
    static func fold(_ line: String) -> String {
        var chunks: [String] = []
        var current = ""
        var octets = 0
        for scalar in line.unicodeScalars {
            let width = String(scalar).utf8.count
            // Continuation lines spend one octet on the leading space.
            let limit = chunks.isEmpty ? self.maxLineOctets : self.maxLineOctets - 1
            if octets + width > limit {
                chunks.append(current)
                current = ""
                octets = 0
            }
            current.unicodeScalars.append(scalar)
            octets += width
        }
        chunks.append(current)
        return chunks.joined(separator: "\r\n ")
    }

    /// UTC timestamp in the basic format the spec uses for absolute instants.
    static func stamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d%02d%02dT%02d%02d%02dZ",
            c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0
        )
    }

    /// Escapes the characters a text value must not carry literally.
    ///
    /// Order matters: the backslash has to go first, or the escapes added
    /// afterwards would be escaped again. Control characters other than
    /// tab are not allowed in a TEXT value at all and are dropped; a
    /// newline becomes the `\n` escape.
    static func escape(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: "\\n")
        return String(String.UnicodeScalarView(escaped.unicodeScalars.filter { scalar in
            scalar == "\t" || (scalar.value >= 0x20 && scalar.value != 0x7F)
        }))
    }
}
