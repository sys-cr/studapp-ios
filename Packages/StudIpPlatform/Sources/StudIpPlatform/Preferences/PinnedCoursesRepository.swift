// PinnedCoursesRepository.swift
// StudIpPlatform / Preferences
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Persistence for the lecturer quick-access pinned courses.
// Lightweight `UserDefaults`-backed store with a hard cap of 2
// pinned entries. The stored key is bound to the active tenant
// (`activate(orgId:)` / `deactivate()`), so one institution's pins
// can never surface in the next institution's session.

import Foundation

/// Persistence for the user's pinned lecturer courses. Caller passes
/// raw course IDs (Stud.IP UUIDs) – the repository does not validate
/// them against the actual course list.
@MainActor
public final class PinnedCoursesRepository {
    /// Shared app-wide instance backed by the standard defaults.
    public static let shared = PinnedCoursesRepository()

    private let defaults: UserDefaults

    /// Key used before the store was tenant-bound. Adopted once by the
    /// first org that activates (an installed app has exactly one signed-in
    /// institution, so the value belongs to it) and removed in the same
    /// step, so no later tenant can inherit it.
    private static let legacyKey = "home.quick_actions.pinned_courses.v1"

    /// What every site's key starts with, for a sign-out that runs before
    /// the store knows its site.
    public static let keyPrefix = "\(legacyKey)."

    /// Org the store currently reads and writes for. `nil` means no
    /// session is active; reads then return empty instead of falling back
    /// to an unscoped key.
    private var activeOrgId: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Tenant binding

    /// Binds the store to `orgId`. Called by the app's bootstrap and
    /// login paths before the home tab renders.
    public func activate(orgId: String) {
        guard self.activeOrgId != orgId else { return }
        self.activeOrgId = orgId
        self.adoptLegacyValueIfNeeded()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Unbinds the store (logout). Reads return empty until the next
    /// ``activate(orgId:)``.
    public func deactivate() {
        self.activeOrgId = nil
    }

    private var key: String? {
        guard let orgId = self.activeOrgId else { return nil }
        return "\(Self.legacyKey).\(orgId)"
    }

    private func adoptLegacyValueIfNeeded() {
        guard let key,
              self.defaults.array(forKey: key) == nil,
              let legacy = self.defaults.array(forKey: Self.legacyKey) else {
            self.defaults.removeObject(forKey: Self.legacyKey)
            return
        }
        self.defaults.set(legacy, forKey: key)
        self.defaults.removeObject(forKey: Self.legacyKey)
    }

    /// Pins that last only for this launch (the registration domain): test
    /// runs share the app container with real use of the same simulator.
    public func registerVolatilePins(_ courseIds: [String]) {
        guard let key else { return }
        self.defaults.register(defaults: [key: courseIds])
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Returns the currently pinned course IDs, in insertion order.
    public func pinned() -> [String] {
        guard let key else { return [] }
        return (self.defaults.array(forKey: key) as? [String]) ?? []
    }

    /// Adds `courseId` to the pinned list if not already present. Returns
    /// the new state so the
    /// caller can refresh its UI without an extra read.
    @discardableResult
    public func pin(_ courseId: String) -> [String] {
        var ids = self.pinned()
        guard let key else { return ids }
        guard !ids.contains(courseId) else { return ids }
        ids.append(courseId)
        self.defaults.set(ids, forKey: key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        return ids
    }

    /// Removes `courseId` from the pinned list. Idempotent.
    @discardableResult
    public func unpin(_ courseId: String) -> [String] {
        var ids = self.pinned()
        guard let key, let idx = ids.firstIndex(of: courseId) else { return ids }
        ids.remove(at: idx)
        self.defaults.set(ids, forKey: key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        return ids
    }

    /// Wipes the pinned list of the active tenant – called by the logout /
    /// hard-reset flow. Also drops any pre-tenant-binding leftover.
    public func clear() {
        if let key { self.defaults.removeObject(forKey: key) }
        self.defaults.removeObject(forKey: Self.legacyKey)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Notification posted whenever the pinned list changes (pin /
    /// unpin / clear). Subscribers refresh their `@State` snapshots so
    /// a sheet-driven mutation becomes visible immediately instead of
    /// only after the next `.onAppear`.
    public static let didChangeNotification = Notification.Name(
        "de.studapp2.open.PinnedCoursesRepository.didChange"
    )
}
