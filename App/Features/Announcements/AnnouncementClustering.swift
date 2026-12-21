//
//  AnnouncementClustering.swift
//  App / Features / Announcements
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure grouping, search filter and ordering behind the clustered
//  announcements list.
//

import Foundation
import StudIpCore

/// One card of the announcements list: institution-wide news or the
/// announcements of a single course.
struct AnnouncementCluster: Identifiable, Hashable {
    let id: String
    let kind: Kind
    let title: String
    let items: [Announcement]

    enum Kind: Hashable {
        case global
        case course

        var icon: String {
            switch self {
            case .global: "building.columns"
            case .course: "graduationcap"
            }
        }
    }
}

enum AnnouncementClustering {
    /// Localized cluster titles that do not come from a course.
    struct FixedTitles {
        let global: String
        let unknownCourse: String
    }

    /// Groups announcements into clusters, applies the search filter and
    /// orders them: the global cluster first, then courses by their newest
    /// post; inside a cluster unread before read, each newest first.
    static func clusters(
        from items: [Announcement],
        searchText: String,
        courseTitles: [String: String],
        isRead: (Announcement) -> Bool,
        fixedTitles: FixedTitles
    ) -> [AnnouncementCluster] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle: String? = trimmed.isEmpty ? nil : trimmed.localizedLowercase

        var globalItems: [Announcement] = []
        var perCourseItems: [String: [Announcement]] = [:]
        for item in items {
            let seminarId = item.seminarId.flatMap { $0.isEmpty ? nil : $0 }
            let courseTitle = seminarId.flatMap { courseTitles[$0] }
            if let needle, self.matches(item, courseTitle: courseTitle, needle: needle) == false {
                continue
            }
            if let seminarId {
                perCourseItems[seminarId, default: []].append(item)
            } else {
                globalItems.append(item)
            }
        }

        var result: [AnnouncementCluster] = []
        let sortedGlobal = self.sortInsideCluster(globalItems, isRead: isRead)
        if sortedGlobal.isEmpty == false {
            result.append(AnnouncementCluster(
                id: "global",
                kind: .global,
                title: fixedTitles.global,
                items: sortedGlobal
            ))
        }
        let perCourseSorted = perCourseItems
            .map { (id: $0.key, items: self.sortInsideCluster($0.value, isRead: isRead)) }
            .sorted { lhs, rhs in
                (lhs.items.first?.chdate ?? .distantPast) > (rhs.items.first?.chdate ?? .distantPast)
            }
        for (id, clusterItems) in perCourseSorted {
            result.append(AnnouncementCluster(
                id: "course:\(id)",
                kind: .course,
                title: courseTitles[id] ?? fixedTitles.unknownCourse,
                items: clusterItems
            ))
        }
        return result
    }

    /// Unread first, then newest first.
    static func sortInsideCluster(
        _ items: [Announcement],
        isRead: (Announcement) -> Bool
    ) -> [Announcement] {
        items.sorted { lhs, rhs in
            let lhsRead = isRead(lhs)
            let rhsRead = isRead(rhs)
            if lhsRead != rhsRead {
                return lhsRead == false
            }
            return lhs.chdate > rhs.chdate
        }
    }

    /// Case-insensitive match on topic, body and the course title.
    static func matches(_ item: Announcement, courseTitle: String?, needle: String) -> Bool {
        if item.topic.localizedLowercase.contains(needle) { return true }
        if item.bodyPlain.localizedLowercase.contains(needle) { return true }
        if let courseTitle, courseTitle.localizedLowercase.contains(needle) { return true }
        return false
    }
}
