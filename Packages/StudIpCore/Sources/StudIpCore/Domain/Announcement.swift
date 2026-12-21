//
//  Announcement.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Domain type for Stud.IP news.
//
//  Persisted state of a Stud.IP announcement. `bodyHtml` is always
//  XSS-sanitized (see HtmlBodySanitizer); `bodyPlain` is the plain-text
//  fallback for VoiceOver, Spotlight, push body and list snippets.
//
//  Systemic tenant isolation: each announcement belongs to exactly one
//  `orgId`. Logout = `AnnouncementRepository.deleteAll(forOrgId:)`.
//
//  The optional `seminarId` reference is only set when the announcement
//  was fetched via `?filter[seminar-id]=<id>` for a specific course –
//  global news (org-wide) have `nil` here. A news item can be assigned to
//  several courses; `courseIds` holds all of them.
//

import Foundation

/// A Stud.IP announcement.
///
/// Key: `(id, orgId)` – the JSON:API `id` is unique within the
/// institution, but collisions can occur across institutions.
public struct Announcement: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id` of the announcement. Stud.IP uses 32-character hex IDs.
    public let id: String

    /// Slug of the institution this announcement belongs to (tenant isolation).
    public let orgId: String

    /// Optional: course context if the announcement was fetched via
    /// `?filter[seminar-id]=…`. `nil` for global institution-wide news.
    public let seminarId: String?

    /// Title / subject.
    public let topic: String

    /// XSS-sanitized HTML body – safe for `WKWebView` rendering.
    /// The raw server body is **never** persisted.
    public let bodyHtml: String

    /// Plain-text fallback derived from the sanitized HTML.
    public let bodyPlain: String

    /// Creation timestamp (Stud.IP `mkdate`).
    public let mkdate: Date

    /// Last modification (Stud.IP `chdate`). Used for sorting + delta sync
    /// (`?filter[updated_since]=`).
    public let chdate: Date

    /// Optional expiry date. The server usually filters expired news out
    /// already, but the client respects the field additionally.
    public let expire: Date?

    /// Every course the announcement is assigned to. Stud.IP lets one news
    /// item be published in several courses; each course branch of a sync
    /// sees it, so the assignment is a set, not a single `seminarId`.
    public let courseIds: Set<String>

    /// Creates an announcement.
    public init(
        id: String,
        orgId: String,
        seminarId: String? = nil,
        topic: String,
        bodyHtml: String,
        bodyPlain: String,
        mkdate: Date,
        chdate: Date,
        expire: Date? = nil,
        courseIds: Set<String>? = nil
    ) {
        self.id = id
        self.orgId = orgId
        self.seminarId = seminarId
        self.topic = topic
        self.bodyHtml = bodyHtml
        self.bodyPlain = bodyPlain
        self.mkdate = mkdate
        self.chdate = chdate
        self.expire = expire
        self.courseIds = courseIds ?? Set([seminarId].compactMap { $0 })
    }

    /// The same announcement seen through another branch: the course
    /// assignments add up, and a known course is never replaced by `nil`
    /// (the user feed carries no course).
    public func mergingAssignments(of other: Announcement) -> Announcement {
        Announcement(
            id: self.id,
            orgId: self.orgId,
            seminarId: self.seminarId ?? other.seminarId,
            topic: self.topic,
            bodyHtml: self.bodyHtml,
            bodyPlain: self.bodyPlain,
            mkdate: self.mkdate,
            chdate: self.chdate,
            expire: self.expire,
            courseIds: self.courseIds.union(other.courseIds)
        )
    }

    /// One entry per `(id, orgId)`, with the course assignments of every
    /// occurrence merged, in first-seen order.
    public static func mergingAssignments(_ announcements: [Announcement]) -> [Announcement] {
        var order: [String] = []
        var merged: [String: Announcement] = [:]
        for announcement in announcements {
            let key = "\(announcement.orgId)|\(announcement.id)"
            if let existing = merged[key] {
                merged[key] = existing.mergingAssignments(of: announcement)
            } else {
                order.append(key)
                merged[key] = announcement
            }
        }
        return order.compactMap { merged[$0] }
    }

    /// `true` if `expire` is in the past. `nil`-expire = never.
    public var isExpired: Bool {
        guard let expire else { return false }
        return expire <= Date()
    }
}

// MARK: - Mapping from JSON:API

public extension Announcement {
    /// Builds an `Announcement` from the JSON:API resource type, sanitizing
    /// the HTML body **before** persistence.
    ///
    /// - Parameters:
    ///   - resource: Decoded `AnnouncementResource` (JSON:API attributes).
    ///   - orgId: Institution slug (tenant isolation).
    ///   - seminarId: Optional, if the caller filtered via `filter[seminar-id]=…`.
    static func from(
        resource: AnnouncementResource,
        orgId: String,
        seminarId: String? = nil
    ) -> Announcement {
        Announcement(
            id: resource.id,
            orgId: orgId,
            seminarId: seminarId,
            topic: resource.topic,
            bodyHtml: HtmlBodySanitizer.sanitize(resource.body),
            bodyPlain: HtmlBodySanitizer.plainText(resource.body),
            mkdate: resource.mkdate,
            chdate: resource.chdate,
            expire: resource.expire
        )
    }
}
