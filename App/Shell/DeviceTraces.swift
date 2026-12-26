//
//  DeviceTraces.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What the app leaves outside Core Data, the Keychain and the file cache:
//  exports and scans in `tmp`, delivered notifications, saved user
//  activities, unfinished chats, per-tenant UserDefaults entries and the cached canteen menus
//  (public, but they reveal the university). Sign-out promises that local
//  data is gone, so these go as well.
//

import Foundation
import StudIpPlatform
import UserNotifications

enum DeviceTraces {
    /// UserDefaults key prefixes that carry per-tenant data – read state,
    /// course colours with the user id in the key, the canteen favourite,
    /// the authors the user hid, when the previous account's background
    /// sync last ran, up to when its activity stream was announced, the
    /// courses it was waiting on a place in, since when App Attest has been
    /// failing, the language of the Stud.IP profile, pinned courses and the arrangement of the home page.
    static let tenantKeyPrefixes = [
        "colorSync.",
        "feat.announcements.read_ids.v1.",
        "feat.mensa.favorite.v1.",
        HiddenAuthorsStore.keyPrefix,
        BackgroundSyncSettings.Key.lastSyncAt,
        BackgroundSyncSettings.Key.lastActivityPollPrefix,
        PendingEnrolmentStore.keyPrefix,
        AppAttestOutageLog.keyPrefix,
        AppLanguagePreference.resolvedKey,
        CourseLayoutRepository.defaultKeyPrefix,
        CourseLayoutRepository.courseKeyPrefix,
        PinnedCoursesRepository.keyPrefix,
        HomeLayoutRepository.keyPrefix
    ]

    static func clear(
        defaults: UserDefaults = .standard,
        temporaryDirectory: URL = FileManager.default.temporaryDirectory
    ) async {
        self.removeTenantKeys(from: defaults)
        self.emptyDirectory(temporaryDirectory)
        FileBlubberDraftStore().removeAll()
        await MensaCacheStore.shared.clearAll()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        // Can take up to a minute on the first call after install; sign-out
        // must not wait for it, and nothing on the login screen depends on it.
        Task.detached(priority: .utility) {
            await NSUserActivity.deleteAllSavedUserActivities()
        }
    }

    static func removeTenantKeys(from defaults: UserDefaults) {
        for key in defaults.dictionaryRepresentation().keys
            where self.tenantKeyPrefixes.contains(where: { key.hasPrefix($0) }) {
            defaults.removeObject(forKey: key)
        }
    }

    /// GDPR export, participant CSV, schedule PDF, ICS and scans are written
    /// here for the share sheet and never cleaned up otherwise.
    static func emptyDirectory(_ directory: URL) {
        let fileManager = FileManager.default
        guard let entries = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for entry in entries {
            try? fileManager.removeItem(at: entry)
        }
    }
}
