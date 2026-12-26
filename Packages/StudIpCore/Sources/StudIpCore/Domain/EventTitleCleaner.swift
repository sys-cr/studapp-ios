//
//  EventTitleCleaner.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Stud.IP composes event/course titles as
//  `<Type>: <Course-Code> <Display-Name>` or
//  `<Course-Code> <Display-Name>`. Examples from the 6.2 wire format:
//    - `"Praktikum: MASS26.774 Diskrete Mathematik I"`
//    - `"Vorlesung: TISS26.413 Logik – Vertiefung"`
//    - `"Colloquium: BISS26.435 Zellbiologie – Grundlagen"`
//
//  The course code is the institution-internal course number (module
//  handbook code, e.g. `MASS26.774`). Students know their courses by
//  name, not code; the code mainly crowds tight UI slots (event rows,
//  home "Today" widget, timetable blocks).
//
//  This utility strips the code at the display layer. Domain objects
//  (``Event/title``, ``ScheduleSlot/title``) stay untouched, so the raw
//  title remains available for search.
//

import Foundation

/// Removes Stud.IP course codes from event and course titles.
public enum EventTitleCleaner {
    /// Removes the Stud.IP course code from a title.
    ///
    /// Matching rule: a course-code token is a contiguous block of
    /// `[A-Z]{2}[A-Z0-9]*` followed by **at least one** `.` segment
    /// (`\.[A-Z0-9]+`), optionally more `.<segment>` suffixes. The token
    /// must be separated from the rest by whitespace. Optionally preceded
    /// by a type prefix (`<Word>: `), which is kept. Two letters at the
    /// start tell a code from a numbering or a name such as "A.1", "V2.0"
    /// or "E.ON".
    ///
    /// Keeps:
    ///   - the optional type prefix ("Praktikum: ", "Vorlesung: ")
    ///   - everything **after** the code token
    ///
    /// Examples:
    ///
    /// ```
    /// "Praktikum: MASS26.774 Diskrete Mathematik I"
    /// → "Praktikum: Diskrete Mathematik I"
    ///
    /// "MASS26.774 Diskrete Mathematik"
    /// → "Diskrete Mathematik"
    ///
    /// "Sondertermin: Klausur"
    /// → "Sondertermin: Klausur"   (no code → unchanged)
    ///
    /// "Diskrete Mathematik"
    /// → "Diskrete Mathematik"
    /// ```
    ///
    /// Whitespace-sensitive: multiple spaces between prefix and rest
    /// are normalized to a single space.
    public static func clean(_ raw: String) -> String {
        // Pattern:
        //   ^(.*?:\s+)?                          ← optional type prefix
        //   ([A-Z]{2}[A-Z0-9]*\.[A-Z0-9]+(?:\.[A-Z0-9]+)*)  ← Course-Code
        //   \s+                                  ← Separator
        //   (.+)$                                ← Rest
        let pattern = #"^(.*?:\s+)?([A-Z]{2}[A-Z0-9]*\.[A-Z0-9]+(?:\.[A-Z0-9]+)*)\s+(.+)$"#

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return raw
        }
        let nsraw = raw as NSString
        let fullRange = NSRange(location: 0, length: nsraw.length)
        guard let match = regex.firstMatch(in: raw, options: [], range: fullRange) else {
            return raw
        }

        let prefix: String = {
            let r = match.range(at: 1)
            guard r.location != NSNotFound else { return "" }
            return nsraw.substring(with: r)
        }()
        let rest = nsraw.substring(with: match.range(at: 3))

        return prefix + rest
    }

    /// The course code ``clean(_:)`` strips, or `nil` when the title has none.
    ///
    /// The calendar export keeps the number, but in its own field rather than
    /// in the title, so a calendar app shows a readable name and the number
    /// stays available to anyone who needs it.
    public static func courseCode(_ raw: String) -> String? {
        let pattern = #"^(.*?:\s+)?([A-Z]{2}[A-Z0-9]*\.[A-Z0-9]+(?:\.[A-Z0-9]+)*)\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsraw = raw as NSString
        let range = NSRange(location: 0, length: nsraw.length)
        guard let match = regex.firstMatch(in: raw, options: [], range: range) else { return nil }
        let code = nsraw.substring(with: match.range(at: 2))
        return code.isEmpty ? nil : code
    }
}
