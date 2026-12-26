//
//  AnnouncementReadStateStore.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Per-org set of announcement ids the user has opened, shared by the
//  announcements list and the home widget.
//

import Foundation

enum AnnouncementReadStateStore {
    /// Posted whenever the persisted read-id set of an org changes.
    /// `userInfo["orgId"]` carries the affected org.
    static let readStateDidChangeNotification = Notification.Name(
        "de.studapp2.open.AnnouncementsViewModel.readStateDidChange"
    )

    /// Namespaced and versioned so a future schema can ignore v1 entries.
    static func storageKey(forOrgId orgId: String) -> String {
        "feat.announcements.read_ids.v1.\(orgId)"
    }

    static func loadReadIds(forOrgId orgId: String, defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: self.storageKey(forOrgId: orgId)) ?? [])
    }

    /// Adds one announcement that was opened outside the announcements list.
    static func markRead(_ id: String, orgId: String, defaults: UserDefaults = .standard) {
        let readIds = self.loadReadIds(forOrgId: orgId, defaults: defaults)
        guard readIds.contains(id) == false else { return }
        self.persistReadIds(readIds.union([id]), forOrgId: orgId, defaults: defaults)
    }

    static func persistReadIds(_ ids: Set<String>, forOrgId orgId: String, defaults: UserDefaults = .standard) {
        defaults.set(Array(ids), forKey: self.storageKey(forOrgId: orgId))
        NotificationCenter.default.post(
            name: self.readStateDidChangeNotification,
            object: nil,
            userInfo: ["orgId": orgId]
        )
    }
}
