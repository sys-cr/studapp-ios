//
//  HiddenAuthorsStore.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  People whose Blubber comments, messages and forum postings the user chose
//  not to see, per org. Stud.IP has no block list the app could write to, and a list
//  on a server of our own would tell a third party whom the user avoids,
//  so hiding is local only. Sign-out removes it with the other per-tenant
//  UserDefaults entries (`DeviceTraces.tenantKeyPrefixes`).
//

import Foundation
import StudIpCore

/// A person the user hid.
struct HiddenAuthor: Codable, Equatable, Identifiable {
    /// Stud.IP user id.
    let id: String
    /// Display name at the time of hiding; `nil` where the app never
    /// showed one (message senders).
    let name: String?
    let hiddenAt: Date
}

/// Nonisolated: the activity poller filters off the main actor.
nonisolated enum HiddenAuthorsStore {
    /// Posted after every change; `userInfo["orgId"]` names the org.
    static let didChangeNotification = Notification.Name("de.studapp2.open.HiddenAuthorsStore.didChange")

    /// Namespaced and versioned; the logout clears every key with it.
    static let keyPrefix = "feat.moderation.hidden_authors.v1."

    static func storageKey(forOrgId orgId: String) -> String {
        self.keyPrefix + orgId
    }

    /// Everyone hidden in `orgId`, most recent first.
    static func all(forOrgId orgId: String, defaults: UserDefaults = .standard) -> [HiddenAuthor] {
        guard let data = defaults.data(forKey: self.storageKey(forOrgId: orgId)),
              let authors = try? JSONDecoder().decode([HiddenAuthor].self, from: data)
        else { return [] }
        return authors.sorted { $0.hiddenAt > $1.hiddenAt }
    }

    static func hiddenIds(forOrgId orgId: String, defaults: UserDefaults = .standard) -> Set<String> {
        Set(self.all(forOrgId: orgId, defaults: defaults).map(\.id))
    }

    /// `activities` without those caused by someone hidden in `orgId`.
    static func withoutHiddenActors(
        _ activities: [Activity],
        orgId: String,
        defaults: UserDefaults = .standard
    ) -> [Activity] {
        let hidden = self.hiddenIds(forOrgId: orgId, defaults: defaults)
        guard hidden.isEmpty == false else { return activities }
        return activities.filter { activity in
            guard let actorId = activity.actorId else { return true }
            return hidden.contains(actorId) == false
        }
    }

    static func hide(
        id: String,
        name: String?,
        orgId: String,
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
        var authors = self.all(forOrgId: orgId, defaults: defaults).filter { $0.id != id }
        authors.append(HiddenAuthor(id: id, name: name, hiddenAt: now))
        self.persist(authors, orgId: orgId, defaults: defaults)
    }

    static func unhide(id: String, orgId: String, defaults: UserDefaults = .standard) {
        let authors = self.all(forOrgId: orgId, defaults: defaults).filter { $0.id != id }
        self.persist(authors, orgId: orgId, defaults: defaults)
    }

    private static func persist(_ authors: [HiddenAuthor], orgId: String, defaults: UserDefaults) {
        let key = self.storageKey(forOrgId: orgId)
        if authors.isEmpty {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(authors) {
            defaults.set(data, forKey: key)
        }
        NotificationCenter.default.post(name: self.didChangeNotification, object: nil, userInfo: ["orgId": orgId])
    }
}
