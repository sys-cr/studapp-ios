//
//  ForumWebPage.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Where a course's forum lives in Stud.IP's web interface, and whether the
//  JSON:API of that version can serve the app's own forum page.
//
//  Stud.IP 6.1 replaced the forum: the start page moved from
//  `course/forum/index` to `course/forum/topics`, and only the new forum has
//  the JSON:API routes the app reads.
//

import Foundation

/// The forum of one Stud.IP installation, by its version.
public enum ForumWebPage {
    /// Address of the course's forum below `root`.
    /// - Parameters:
    ///   - courseId: the course whose forum opens.
    ///   - root: web root of the Stud.IP installation.
    ///   - studipVersion: as announced by the site, e.g. `"6.0"`.
    public static func url(courseId: String, below root: URL, studipVersion: String?) -> URL? {
        SiteURLs.coursePage(self.path(studipVersion: studipVersion), courseId: courseId, below: root)
    }

    /// Address of the course's forum at `organization`; `nil` without a web root.
    public static func url(courseId: String, of organization: Organization) -> URL? {
        guard let root = organization.studIpWebRoot else { return nil }
        return self.url(courseId: courseId, below: root, studipVersion: organization.studipVersion)
    }

    /// The forum's start page, relative to `dispatch.php/course/`.
    public static func path(studipVersion: String?) -> String {
        self.hasRedesignedForum(studipVersion) ? "forum/topics" : "forum/index"
    }

    /// Whether `version` is 6.1 or newer. An unknown version counts as new;
    /// the forum page then finds out by asking.
    public static func hasRedesignedForum(_ version: String?) -> Bool {
        guard let version else { return true }
        let parts = version.split(separator: ".").map { part in Int(part.prefix(while: \.isNumber)) }
        guard let first = parts.first, let major = first else { return true }
        let minor = parts.count > 1 ? parts[1] ?? 0 : 0
        return (major, minor) >= (6, 1)
    }
}

/// Whether an institution's forums exist in the app.
public enum ForumCapability {
    /// Feature key in the institution's directory record.
    public static let featureKey = "forum"

    /// `true` when the site announces the forum. A site that does not name it,
    /// such as one with an older plugin, has not switched it on: the app then
    /// shows nothing of the forum.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }

    /// Whether the app offers the forums of all courses: only where the site
    /// switched the forum on, and not before Stud.IP 6.1, where the app cannot
    /// read any.
    public static func isOverviewAvailable(for organization: Organization) -> Bool {
        self.isEnabled(for: organization)
            && ForumWebPage.hasRedesignedForum(organization.studipVersion)
    }
}
