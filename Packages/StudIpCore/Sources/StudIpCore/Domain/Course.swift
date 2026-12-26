//
// Course.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Domain type for Stud.IP courses.
//
// Tenant-isolated via `orgId`. `semesterId` is the key under which the
// course is grouped in the course list – comes either from the
// `?filter[semester]=` query parameter at fetch time (contextual
// assignment, deterministic) or from the `start-semester` relationship
// once the JsonApiClient surfaces relationships later.
//
// `colorGroup` is the user-specific color marker of the course
// (`seminar_user.gruppe`, 0–8) – updated via Course/withColorGroup(_:)
// from the `course-memberships` sync without invalidating the original
// `Course` record (immutable-by-default).
//
// Security: `descriptionHtml` is always filtered through HtmlBodySanitizer
// (defense-in-depth, same rule as Announcement.bodyHtml and
// Event.descriptionHtml).
//

import Foundation

/// A Stud.IP course / class.
public struct Course: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id`. Unique within the institution.
    public let id: String

    /// Institution slug (tenant isolation).
    public let orgId: String

    /// Foreign key to Semester/id. In fetches by semester (`?filter[semester]=…`)
    /// set contextually – all courses on a page share the same semester.
    /// Optional because the decoder does not surface the
    /// `start-semester` relationship.
    public let semesterId: String?

    /// Visible course name.
    public let title: String

    /// Optional subtitle line.
    public let subtitle: String?

    /// Institution's course number, e.g. "INF26.042". Optional.
    public let number: String?

    /// XSS-sanitized HTML description (may be empty).
    public let descriptionHtml: String

    /// Plain-text fallback of the description – for list snippets and
    /// VoiceOver.
    public let descriptionPlain: String

    /// Location / room, if set.
    public let location: String?

    /// Stud.IP `seminar.status` (1=lecture, 2=seminar, 3=tutorial,
    /// 4=lab, 5=colloquium, …). Mapping see the `sem_types` table.
    public let courseType: Int

    /// User-specific colour group (`seminar_user.gruppe`, 0–8). Every
    /// value is a real Stud.IP colour, including 0. `nil` means the group
    /// is not known yet – the UI then falls back to a colour derived from
    /// the course id.
    public let colorGroup: Int?

    /// The colour groups Stud.IP has a colour for (`gruppe0` – `gruppe8`).
    public static let colorGroupRange = 0 ... 8

    /// Whether the course is a Stud.IP study group. Study groups are listed
    /// apart from regular courses and are not bound to a semester.
    public let isStudyGroup: Bool

    /// Picture the course set in Stud.IP; `nil` when it shows the default.
    public let avatarURL: URL?

    /// Creates a course.
    public init(
        id: String,
        orgId: String,
        semesterId: String? = nil,
        title: String,
        subtitle: String? = nil,
        number: String? = nil,
        descriptionHtml: String = "",
        descriptionPlain: String = "",
        location: String? = nil,
        courseType: Int = 0,
        colorGroup: Int? = nil,
        isStudyGroup: Bool = false,
        avatarURL: URL? = nil
    ) {
        self.id = id
        self.orgId = orgId
        self.semesterId = semesterId
        self.title = title
        self.subtitle = subtitle
        self.number = number
        self.descriptionHtml = descriptionHtml
        self.descriptionPlain = descriptionPlain
        self.location = location
        self.courseType = courseType
        self.colorGroup = colorGroup.flatMap { Self.colorGroupRange.contains($0) ? $0 : nil }
        self.isStudyGroup = isStudyGroup
        self.avatarURL = avatarURL
    }

    // MARK: - Convenience

    /// Returns a copy with an updated colorGroup marker.
    /// Used by the color sync pass after the membership fetch without
    /// mutating the original `Course` struct.
    public func withColorGroup(_ value: Int) -> Course {
        Course(
            id: self.id,
            orgId: self.orgId,
            semesterId: self.semesterId,
            title: self.title,
            subtitle: self.subtitle,
            number: self.number,
            descriptionHtml: self.descriptionHtml,
            descriptionPlain: self.descriptionPlain,
            location: self.location,
            courseType: self.courseType,
            colorGroup: value,
            isStudyGroup: self.isStudyGroup,
            avatarURL: self.avatarURL
        )
    }

    /// Display-ready title for every UI surface. Same algorithm as
    /// ``EventTitleCleaner`` – Stud.IP composes course titles as
    /// `<Type>: <Course-Code> <Name>` (e.g.
    /// `"Vorlesung: TISS26.413 Logik – Vertiefung"`),
    /// and the institution-internal course code is irrelevant in the
    /// student-facing UI. Every UI render site **must** read
    /// `displayTitle` instead of `title` so the cleanup is applied
    /// uniformly across nav bars, list rows, widget cards, Handoff
    /// payloads, etc. `title` itself stays as the raw Stud.IP value
    /// for search, sorting and roundtrips to the API.
    public var displayTitle: String {
        EventTitleCleaner.clean(self.title)
    }

    /// 1- to 2-character monogram for the course avatar. First letter of
    /// the title, plus first letter of the second word (if any).
    /// Diacritics are reduced to ASCII uppercase via Unicode normalization
    /// and uppercasing – `"Übung"` → `"U"`.
    public var monogram: String {
        let words = self.title
            .split(whereSeparator: { $0.isWhitespace || $0 == "\u{2013}" || $0 == "\u{2014}" })
            .filter(\.isNotEmpty)
        guard let first = words.first?.first else { return "?" }
        let firstChar = Self.foldedUppercase(String(first))
        if words.count >= 2, let second = words[1].first {
            return firstChar + Self.foldedUppercase(String(second))
        }
        return firstChar
    }

    /// ASCII uppercase from a single-character string (diacritics are
    /// folded, `Locale("en_US_POSIX")` → reproducible across devices).
    private static func foldedUppercase(_ char: String) -> String {
        let folded = char.folding(
            options: .diacriticInsensitive,
            locale: Locale(identifier: "en_US_POSIX")
        )
        return folded.uppercased()
    }
}

// MARK: - Mapping from JSON:API

public extension Course {
    /// Builds a Course from the JSON:API resource type and sanitizes the
    /// HTML description **before** persistence.
    ///
    /// - Parameters:
    /// - resource: Stud.IP course resource.
    /// - orgId: Tenant key.
    /// - semesterId: Active semester filter at fetch time
    /// (`?filter[semester]=…`). On `nil` the field stays empty and
    /// must be filled later once the sync pass resolves the semester
    /// from the relationship.
    /// - colorGroup: Initial colour group (default `nil` = not known yet).
    /// Set after the `course-memberships` sync via withColorGroup(_:).
    static func from(
        resource: CourseResource,
        orgId: String,
        semesterId: String? = nil,
        colorGroup: Int? = nil
    ) -> Course {
        let rawDescription = resource.description ?? ""
        // For `users/{id}/courses?filter[semester]=…` the caller sets the
        // explicit path `semesterId` and it takes precedence. For
        // `courses/{id}` (single-course fetch, e.g. CourseDetailView cold
        // start) there is no path context – fall back to the
        // `start-semester` relationship from the resource.
        let resolvedSemesterId = semesterId ?? resource.startSemesterId
        return Course(
            id: resource.id,
            orgId: orgId,
            semesterId: resolvedSemesterId,
            title: resource.title,
            subtitle: resource.subtitle,
            number: resource.courseNumber,
            descriptionHtml: HtmlBodySanitizer.sanitize(rawDescription),
            descriptionPlain: HtmlBodySanitizer.plainText(rawDescription),
            location: resource.location,
            courseType: resource.courseType,
            colorGroup: colorGroup,
            isStudyGroup: resource.isStudyGroup,
            avatarURL: resource.avatarURL
        )
    }
}
