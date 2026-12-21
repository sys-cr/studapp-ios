//
// BackgroundSyncSettings.swift
// StudIpPlatform / Sync
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// UserDefaults wrapper for the background-sync preferences. Single
// persistence point so the settings view, AppEntry, service, and
// notification dispatcher read and write the same truth value (lean,
// single source of truth).
//
// Defaults (privacy-by-design, §opt-out variant):
// - Background sync: on (default `true`) – privacy-friendly,
// since it is purely local polling of the Stud.IP API
// with no external trackers. The user may opt out.
// - Notifications: off (default `false`) – push permission
// requires an explicit user tap (Apple HIG);
// we only request it when toggled on.
//

import Foundation

/// Persistence wrapper for the two background-sync toggles plus the
/// `lastSuccessAt` stamp of the last sync run (used for the "Last
/// updated X min ago" display in the settings).
///
/// Uses `UserDefaults.standard`. Not org-isolated – the toggles are
/// app-wide (the user decides once; applies to all universities they
/// add later). Tenant isolation only applies in the data layer, not
/// to user preferences. The one per-organisation value is the
/// activity-stream baseline, which is account data rather than a
/// preference.
///
/// `@unchecked Sendable`: the only stored property is a `UserDefaults`,
/// which is thread-safe but not annotated `Sendable`.
public final class BackgroundSyncSettings: @unchecked Sendable {
    // MARK: - Keys

    /// UserDefaults keys used by the settings.
    public enum Key {
        /// Key of the background-sync toggle.
        public static let backgroundSyncEnabled = "sync.background.enabled"
        /// Key of the notifications toggle.
        public static let notificationsEnabled = "sync.notifications.enabled"
        /// Key of the timestamp of the last successful sync.
        public static let lastSyncAt = "sync.last_sync_at"
        /// Prefix of the per-organisation key holding up to when the
        /// activity stream has been read; the org id follows it. Account
        /// data: it is removed at sign-out.
        public static let lastActivityPollPrefix = "sync.activity.last_poll."
        /// Key of the background-refresh interval the signed-in site asks
        /// for, in minutes.
        public static let siteRefreshMinutes = "sync.background.site_interval_minutes"
    }

    // MARK: - Storage

    private let defaults: UserDefaults

    /// Creates the settings on the given defaults store, enabling background sync on first run.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Initial default for background sync: `true`. We set it
        // explicitly on the first run so `bool(forKey:)` (default `false`)
        // does not accidentally interpret it as off.
        if defaults.object(forKey: Key.backgroundSyncEnabled) == nil {
            defaults.set(true, forKey: Key.backgroundSyncEnabled)
        }
    }

    // MARK: - Properties

    /// Is background sync (system trigger via `BGAppRefreshTask`) enabled?
    public var isBackgroundSyncEnabled: Bool {
        get { self.defaults.bool(forKey: Key.backgroundSyncEnabled) }
        set { self.defaults.set(newValue, forKey: Key.backgroundSyncEnabled) }
    }

    /// Are local notifications after a successful sync (permission
    /// requested from the user in the OS dialog) enabled?
    public var areNotificationsEnabled: Bool {
        get { self.defaults.bool(forKey: Key.notificationsEnabled) }
        set { self.defaults.set(newValue, forKey: Key.notificationsEnabled) }
    }

    /// Timestamp of the last successfully completed sync run
    /// (foreground or background – no distinction).
    public var lastSyncAt: Date? {
        get { self.defaults.object(forKey: Key.lastSyncAt) as? Date }
        set { self.defaults.set(newValue, forKey: Key.lastSyncAt) }
    }

    /// Earliest interval in minutes between two background refreshes that
    /// the signed-in site asks for (discovery `sync.backgroundIntervalMinutes`);
    /// `nil` when it names none. Kept here so a refresh the system starts
    /// in a fresh process schedules its successor with it too.
    public var siteRefreshMinutes: Int? {
        get { self.defaults.object(forKey: Key.siteRefreshMinutes) as? Int }
        set { self.defaults.set(newValue, forKey: Key.siteRefreshMinutes) }
    }

    /// The site's interval (``siteRefreshMinutes``) when it is at least 15
    /// minutes, otherwise `fallback`. iOS treats either as the earliest
    /// start of the next refresh, not as a promise.
    public func refreshInterval(default fallback: TimeInterval) -> TimeInterval {
        guard let minutes = self.siteRefreshMinutes, minutes >= 15 else { return fallback }
        return TimeInterval(minutes) * 60
    }

    /// Up to when the organisation's activity stream has been read and
    /// announced; `nil` before the first background run for it.
    public func lastActivityPoll(forOrgId orgId: String) -> Date? {
        self.defaults.object(forKey: Key.lastActivityPollPrefix + orgId) as? Date
    }

    /// Stores up to when the organisation's activity stream has been read;
    /// `nil` forgets it, so the next run only sets a new baseline.
    public func setLastActivityPoll(_ date: Date?, forOrgId orgId: String) {
        self.defaults.set(date, forKey: Key.lastActivityPollPrefix + orgId)
    }
}
