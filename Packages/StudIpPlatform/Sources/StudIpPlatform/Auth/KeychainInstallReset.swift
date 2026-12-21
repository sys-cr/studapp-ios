//
//  KeychainInstallReset.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Keychain items outlive an uninstall, UserDefaults and the local store do
//  not. On the first launch of an install the app therefore removes what a
//  previous install left in the Keychain: OAuth tokens, calendar keys and
//  device ids. A marker in UserDefaults records that the check ran; it goes
//  with the uninstall, so the next install checks again.
//
//  An update of an older build has no marker either, but still has its
//  session in the store; its items stay.
//

import Foundation
import Security

/// Removes the Keychain items of a previous install on the first launch.
public enum KeychainInstallReset {
    /// UserDefaults key of the per-install marker.
    public static let markerKey = "app.install.keychain_checked.v1"

    /// Common prefix of every Keychain service the app writes
    /// (`…tokens.<orgId>`, `…ical.keys`, `…device-id`).
    public static let servicePrefix = "de.studapp2.open."

    /// Whether the Keychain is to be cleared: first launch of this install
    /// (no marker) and no stored session that could still own the items.
    public static func needsReset(markerPresent: Bool, hasStoredSession: Bool) -> Bool {
        markerPresent == false && hasStoredSession == false
    }

    /// Runs the check once per install. Calls `clear` when
    /// ``needsReset(markerPresent:hasStoredSession:)`` holds and sets the
    /// marker in any case. Returns whether `clear` ran.
    @discardableResult
    public static func runOnce(
        defaults: UserDefaults = .standard,
        hasStoredSession: Bool,
        clear: () -> Void = { _ = KeychainInstallReset.deleteItems() }
    ) -> Bool {
        let markerPresent = defaults.bool(forKey: self.markerKey)
        let reset = self.needsReset(markerPresent: markerPresent, hasStoredSession: hasStoredSession)
        if reset {
            clear()
        }
        defaults.set(true, forKey: self.markerKey)
        return reset
    }

    /// Deletes every generic-password item whose service starts with
    /// `prefix`, in every access group the process can read (the shared
    /// group of the File Provider extension included). Returns the number
    /// of items removed.
    @discardableResult
    public static func deleteItems(servicePrefix prefix: String = Self.servicePrefix) -> Int {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let items = result as? [[String: Any]]
        else { return 0 }
        var removed = 0
        for attributes in items {
            guard let service = attributes[kSecAttrService as String] as? String,
                  service.hasPrefix(prefix)
            else { continue }
            var deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service
            ]
            if let account = attributes[kSecAttrAccount as String] as? String {
                deleteQuery[kSecAttrAccount as String] = account
            }
            if let group = attributes[kSecAttrAccessGroup as String] as? String {
                deleteQuery[kSecAttrAccessGroup as String] = group
            }
            if SecItemDelete(deleteQuery as CFDictionary) == errSecSuccess {
                removed += 1
            }
        }
        return removed
    }
}
