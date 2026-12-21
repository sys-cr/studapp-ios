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
    /// - Parameter studipVersion: as announced by the site, e.g. `"6.0"`.
    public static func url(courseId: String, below root: URL, studipVersion: String?) -> URL? {
        SiteURLs.page("dispatch.php/course/\(self.path(studipVersion: studipVersion))?cid=\(courseId)", below: root)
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
