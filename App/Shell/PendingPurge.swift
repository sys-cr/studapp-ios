//
//  PendingPurge.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The sign-out leaves two slow steps running after the login screen is
//  back: the file-cache purge and the Spotlight clear. Quit the app in that
//  window and they would be lost – downloaded files and search entries
//  of the previous account would stay on the device. The teardown notes
//  what it still owes before it starts, and the next launch finishes it.
//

import Foundation

/// Persistent list of purges a sign-out started but has not finished.
///
/// Holds org slugs and a flag – no account data.
final class PendingPurge: @unchecked Sendable {
    static let fileCacheKey = "teardown.pendingPurge.fileCacheOrgIds.v1"
    static let spotlightKey = "teardown.pendingPurge.spotlight.v1"

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Orgs whose downloaded files still have to go.
    var fileCacheOrgIds: Set<String> {
        self.lock.withLock { Set(self.defaults.stringArray(forKey: Self.fileCacheKey) ?? []) }
    }

    /// Whether the Spotlight index still holds the previous account's items.
    var spotlight: Bool {
        self.defaults.bool(forKey: Self.spotlightKey)
    }

    func noteFileCache(_ orgId: String) {
        self.updateFileCache { $0.insert(orgId) }
    }

    func settleFileCache(_ orgId: String) {
        self.updateFileCache { $0.remove(orgId) }
    }

    func noteSpotlight() {
        self.defaults.set(true, forKey: Self.spotlightKey)
    }

    func settleSpotlight() {
        self.defaults.removeObject(forKey: Self.spotlightKey)
    }

    private func updateFileCache(_ change: (inout Set<String>) -> Void) {
        self.lock.withLock {
            var ids = Set(self.defaults.stringArray(forKey: Self.fileCacheKey) ?? [])
            change(&ids)
            if ids.isEmpty {
                self.defaults.removeObject(forKey: Self.fileCacheKey)
            } else {
                self.defaults.set(ids.sorted(), forKey: Self.fileCacheKey)
            }
        }
    }
}
