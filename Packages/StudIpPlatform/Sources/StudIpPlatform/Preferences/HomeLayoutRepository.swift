// HomeLayoutRepository.swift
// StudIpPlatform / Preferences
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Home-tab widget layout persistence. Lightweight: backed
// by `UserDefaults`, scoped per org – the stored keys carry the active
// org's slug (`activate(orgId:)` / `deactivate()`). No CoreData
// dependency – layout is a presentation preference, not domain data.
// Slot enum + default order are encoded here so the home cover and
// the "Add widget" sheet share the same source of truth.

import Foundation

/// Catalog of home-tab widgets the user can toggle on / reorder.
/// The raw values are persisted in `UserDefaults` – renaming a case
/// requires a migration. The previous raw value `lecturerQuickActions`
/// is still accepted on read (see `init(rawValue:)`-fallback in
/// `HomeLayoutRepository/visibleSlots`) so existing pre-rename
/// preferences survive the upgrade.
public enum HomeWidgetSlot: String, CaseIterable, Hashable, Sendable, Codable {
    case today
    case announcements
    case recentCourses
    case recentFiles
    case recentMessages
    case profile
    /// Pinned courses as quick-tap cards on the home tab (stored in
    /// ``PinnedCoursesRepository``). Lecturers additionally get the
    /// quick-action strip on their own courses.
    case pinnedCourses

    /// Mensa day-menu widget (opt-in, default-off). Only renders when the
    /// institution's org record carries a usable mensa provider.
    case mensa

    /// Opt-in entry point into Blubber chats (default off). Adding it starts
    /// the chat sync; removing it deletes every local chat row.
    case blubber

    /// Opt-in list of the latest forum discussions of all current courses
    /// (default off). Only renders where the app can read the forums.
    case forum

    /// Whether the "Add widget" sheet shows a toggle for this
    /// slot. A slot without a rendered widget (profile) stays out of the
    /// user-toggleable list – a toggle that has no visible effect erodes
    /// trust faster than a missing entry. The slot still lives in the enum
    /// so persisted preferences from earlier builds keep deserializing.
    public var isUserToggleable: Bool {
        switch self {
        case .profile:
            // Reserved slot – no widget rendered today
            // (HomeCoverView returns an `EmptyView`).
            false
        case .mensa:
            // Opt-in, default-off niche widget. The toggle still only has a
            // visible effect when the org actually provides mensa data; the
            // widget renders nothing otherwise (graceful capability gating).
            true
        case .blubber:
            // Opt-in chat entry point; the add sheet hides it unless the
            // institution lists Blubber as a feature.
            true
        case .forum:
            // Opt-in; the add sheet hides it where the app has no forums.
            true
        case .today, .announcements, .recentCourses, .recentFiles, .recentMessages, .pinnedCourses:
            true
        }
    }

    /// Default visibility – same set for every role, including the
    /// pinned-courses quick access. Lecturer differentiation is handled
    /// at the widget level, not via the catalogue. `profile` renders
    /// nothing and is absent here; the current course is opt-in.
    public static func defaultVisible() -> Set<HomeWidgetSlot> {
        [
            .today,
            .announcements,
            .recentFiles,
            .pinnedCourses
        ]
    }

    /// Migration helper. Pre-rename preferences carried the
    /// `lecturerQuickActions` raw value; map it to ``pinnedCourses``
    /// on read so existing toggles survive the upgrade. Public for
    /// the repository.
    public static func parseLegacyRawValue(_ raw: String) -> HomeWidgetSlot? {
        if let slot = HomeWidgetSlot(rawValue: raw) {
            return slot
        }
        if raw == "lecturerQuickActions" {
            return .pinnedCourses
        }
        return nil
    }
}

/// UserDefaults-backed home-layout store. Single shared instance
/// the layout is a presentation preference, not a per-feature state.
@MainActor
public final class HomeLayoutRepository {
    /// Shared app-wide instance backed by the standard defaults.
    public static let shared = HomeLayoutRepository()

    private let defaults: UserDefaults

    /// Keys used before the store was tenant-bound. The first org that
    /// activates adopts their values (an installed app has exactly one
    /// signed-in institution, so the layout belongs to it); the unscoped
    /// keys are removed in the same step so no later tenant inherits them.
    private static let legacyVisibleKey = "\(keyPrefix)visible_slots.v1"
    private static let legacyOrderKey = "\(keyPrefix)slot_order.v1"

    /// What every key of the store starts with, for a sign-out that runs
    /// before the store knows its site.
    public static let keyPrefix = "home.layout."

    /// Org the store currently reads and writes for. `nil` means no
    /// session is active; reads then return the role-neutral defaults.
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
        self.adoptLegacyValuesIfNeeded()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Unbinds the store (logout). Reads fall back to the defaults until
    /// the next ``activate(orgId:)``.
    public func deactivate() {
        self.activeOrgId = nil
    }

    private var visibleKey: String? {
        self.scopedKey(Self.legacyVisibleKey)
    }

    private var orderKey: String? {
        self.scopedKey(Self.legacyOrderKey)
    }

    private func scopedKey(_ base: String) -> String? {
        guard let orgId = self.activeOrgId else { return nil }
        return "\(base).\(orgId)"
    }

    private func adoptLegacyValuesIfNeeded() {
        for legacy in [Self.legacyVisibleKey, Self.legacyOrderKey] {
            defer { self.defaults.removeObject(forKey: legacy) }
            guard let key = self.scopedKey(legacy),
                  self.defaults.array(forKey: key) == nil,
                  let value = self.defaults.array(forKey: legacy) else { continue }
            self.defaults.set(value, forKey: key)
        }
    }

    // MARK: - Visible slots

    /// Returns the set of slots the user has currently enabled.
    /// On first access (no key present), returns the role-neutral
    /// default. Migration: legacy raw values
    /// (`lecturerQuickActions`) are remapped via
    /// `HomeWidgetSlot.parseLegacyRawValue` so existing preferences
    /// survive the upgrade.
    public func visibleSlots() -> Set<HomeWidgetSlot> {
        guard
            let key = self.visibleKey,
            let raw = self.defaults.array(forKey: key) as? [String]
        else {
            return HomeWidgetSlot.defaultVisible()
        }
        let parsed = raw.compactMap(HomeWidgetSlot.parseLegacyRawValue)
        return Set(parsed)
    }

    /// Stores the enabled slots for the active organization and posts a change notification.
    public func setVisibleSlots(_ slots: Set<HomeWidgetSlot>) {
        guard let key = self.visibleKey else { return }
        let raw = slots.map(\.rawValue).sorted()
        self.defaults.set(raw, forKey: key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Applies `slots` for the active organization **without writing
    /// them to disk**: the values land in the registration domain, so a
    /// UI-test run that switches a widget on does not change what the
    /// person sees the next time they open the app themselves.
    public func registerVolatileVisibleSlots(_ slots: Set<HomeWidgetSlot>) {
        guard let key = self.visibleKey else { return }
        self.defaults.register(defaults: [key: slots.map(\.rawValue).sorted()])
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Resets visibility to the role-neutral default. Returns the
    /// set so the caller can mirror the UI state without a separate
    /// read.
    @discardableResult
    public func resetToDefault() -> Set<HomeWidgetSlot> {
        let defaults = HomeWidgetSlot.defaultVisible()
        self.setVisibleSlots(defaults)
        self.clearCustomOrder()
        return defaults
    }

    // MARK: - Slot order

    /// Returns the user's chosen slot order. Returns the canonical
    /// `allCases` order on first access – the order, not the
    /// visibility, determines how the wiggle-mode drag stores its
    /// result. A slot the stored order does not know yet follows at the
    /// end; without a place it could never be shown.
    public func slotOrder() -> [HomeWidgetSlot] {
        guard
            let key = self.orderKey,
            let raw = self.defaults.array(forKey: key) as? [String]
        else {
            return HomeWidgetSlot.allCases
        }
        let stored = raw.compactMap(HomeWidgetSlot.parseLegacyRawValue)
        return stored + HomeWidgetSlot.allCases.filter { stored.contains($0) == false }
    }

    /// `order` with the slots in `shown` rearranged among their own places.
    /// A slot that currently renders nothing keeps its position.
    public static func order(
        _ order: [HomeWidgetSlot], withShownSlots shown: [HomeWidgetSlot]
    ) -> [HomeWidgetSlot] {
        var remaining = shown[...]
        return order.map { shown.contains($0) ? remaining.removeFirst() : $0 }
    }

    /// Stores the slot order for the active organization.
    public func setSlotOrder(_ order: [HomeWidgetSlot]) {
        guard let key = self.orderKey else { return }
        let raw = order.map(\.rawValue)
        self.defaults.set(raw, forKey: key)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Notification posted whenever the layout changes (visibility,
    /// order, or default reset). Subscribers refresh their `@State`
    /// snapshots so a sheet-driven mutation becomes visible immediately
    /// instead of only after the next `.onAppear`.
    public static let didChangeNotification = Notification.Name(
        "de.studapp2.open.HomeLayoutRepository.didChange"
    )

    private func clearCustomOrder() {
        guard let key = self.orderKey else { return }
        self.defaults.removeObject(forKey: key)
    }

    /// Drops this tenant's stored layout. Part of the logout and the
    /// local-data-erasure paths, so the next institution starts from the
    /// role-neutral default instead of inheriting a stranger's home screen.
    public func clear() {
        if let key = self.visibleKey { self.defaults.removeObject(forKey: key) }
        if let key = self.orderKey { self.defaults.removeObject(forKey: key) }
        self.defaults.removeObject(forKey: Self.legacyVisibleKey)
        self.defaults.removeObject(forKey: Self.legacyOrderKey)
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}
