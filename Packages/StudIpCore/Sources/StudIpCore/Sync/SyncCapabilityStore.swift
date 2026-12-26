//
//  SyncCapabilityStore.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Process-wide store of per-(orgId, resource) sync capability flags.
//
//  Currently the only capability tracked here is whether the server
//  accepts the `?filter[updated_since]=…` delta-sync filter. Stud.IP
//  6.2 rejects it with HTTP 400 `Filter parameter updated_since is not
//  allowed.` on every resource we care about; we learn that reactively
//  on the first failing request and stop sending the filter from then
//  on.
//
//  Persistence rationale: an in-memory-only flag would re-emit
//  ~50 × 400 responses (one per course × per resource) on every
//  cold-start before the capability is relearnt – wasted server load
//  and a measurable cold-start cost. The store persists the flag per `(orgId, resource)` in `UserDefaults` so the
//  app skips delta filters on cold-start once the server has
//  rejected them. On logout / org-switch the flag is cleared so a
//  fresh login against a (possibly upgraded) server starts on a
//  clean slate.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Tracker of "this server rejects `updated_since`" – persisted in
/// UserDefaults so the cold-start path skips delta filters from the
/// first request on after the first observation.
///
/// Singleton because every sync service needs the same view, and
/// threading it through every constructor would bloat the surface for
/// what is essentially a process-wide capability cache.
public actor SyncCapabilityStore {
    /// Shared instance.
    public static let shared = SyncCapabilityStore()

    private struct Key: Hashable {
        let orgId: String
        let resource: SyncResource

        var storageString: String {
            "\(self.orgId)::\(self.resource.rawValue)"
        }

        static func from(storageString: String) -> Key? {
            let parts = storageString.split(separator: "::", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let resource = SyncResource(rawValue: String(parts[1])) else {
                return nil
            }
            return Key(orgId: String(parts[0]), resource: resource)
        }
    }

    private var updatedSinceRejected: Set<Key>
    private let defaults: UserDefaults
    private let defaultsKey = "de.studapp2.open.sync.capability.updated_since_rejected"

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "core.sync.capability"
    )

    /// Designated init. `UserDefaults.standard` in production; tests
    /// inject a temporary suite to avoid polluting global state.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let raw = defaults.array(forKey: self.defaultsKey) as? [String] ?? []
        let restored = Set(raw.compactMap(Key.from(storageString:)))
        self.updatedSinceRejected = restored
        if restored.isNotEmpty {
            Self.logger.info(
                "Loaded \(restored.count, privacy: .public) persisted updated_since rejections – cold-start skips delta filter"
            )
        }
    }

    /// Has the server rejected the `updated_since` filter for this
    /// (org × resource) combo? Reads the merged in-memory + persisted
    /// state.
    public func isUpdatedSinceRejected(orgId: String, resource: SyncResource) -> Bool {
        self.updatedSinceRejected.contains(Key(orgId: orgId, resource: resource))
    }

    /// Record that the server rejected `updated_since` for this combo.
    /// Logs once on first observation, then persists to UserDefaults
    /// so the next cold-start skips the filter from the first request.
    public func markUpdatedSinceRejected(orgId: String, resource: SyncResource) {
        let key = Key(orgId: orgId, resource: resource)
        let (inserted, _) = self.updatedSinceRejected.insert(key)
        guard inserted else { return }
        self.persist()
        Self.logger.notice(
            """
            Server rejected updated_since – disabling delta sync: orgId=\(orgId, privacy: .private(mask: .hash)) \
            resource=\(resource.rawValue, privacy: .public)
            """
        )
    }

    /// Drop all flags for one org. Called on logout / org switch so a
    /// re-login against a different (perhaps upgraded) Stud.IP server
    /// starts from a clean slate.
    public func clear(orgId: String) {
        let before = self.updatedSinceRejected.count
        self.updatedSinceRejected = self.updatedSinceRejected.filter { $0.orgId != orgId }
        guard self.updatedSinceRejected.count != before else { return }
        self.persist()
    }

    private func persist() {
        let raw = self.updatedSinceRejected.map(\.storageString).sorted()
        self.defaults.set(raw, forKey: self.defaultsKey)
    }
}
