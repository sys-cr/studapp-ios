//
//  DisclaimerConfirmationStore.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Remembers which operator-notice version the person last confirmed, per
//  site. The gate (``DisclaimerGate``) compares the announced version with
//  the one stored here to decide whether to show the notice again.
//
//  Persisted in UserDefaults because the confirmation must survive app
//  restarts: the person confirms a site's notice once, not on every cold
//  start. Keyed by the stable ``Organization/id`` so two sites never share
//  a confirmation.
//

import Foundation

/// Per-site record of the confirmed disclaimer version.
///
/// An actor because the shell reads it on the session-restore path while a
/// confirmation may be written from the UI; the state is a small
/// `[orgId: version]` map mirrored to UserDefaults.
public actor DisclaimerConfirmationStore {
    /// Shared instance used by the app.
    public static let shared = DisclaimerConfirmationStore()

    private var confirmed: [String: String]
    private let defaults: UserDefaults
    private let defaultsKey = "de.studapp2.open.disclaimer.confirmed_versions"

    /// Designated init. `UserDefaults.standard` in production; tests inject
    /// a temporary suite so they do not touch global state.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.confirmed = (defaults.dictionary(forKey: self.defaultsKey) as? [String: String]) ?? [:]
    }

    /// The version the person last confirmed for `orgId`, or `nil`.
    public func confirmedVersion(orgId: String) -> String? {
        self.confirmed[orgId]
    }

    /// Stores `version` as confirmed for `orgId`, so the notice is not
    /// shown again until the operator changes it.
    public func confirm(orgId: String, version: String) {
        guard self.confirmed[orgId] != version else { return }
        self.confirmed[orgId] = version
        self.persist()
    }

    /// Drops every confirmation. Part of erasing all local data, not of a
    /// sign-out: the person should not have to confirm an unchanged notice
    /// again after signing back in.
    public func clearAll() {
        self.confirmed = [:]
        self.defaults.removeObject(forKey: self.defaultsKey)
    }

    /// Drops the confirmation of one site.
    public func clear(orgId: String) {
        guard self.confirmed.removeValue(forKey: orgId) != nil else { return }
        self.persist()
    }

    private func persist() {
        self.defaults.set(self.confirmed, forKey: self.defaultsKey)
    }
}
