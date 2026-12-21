//
//  MensaPreferenceRepository.swift
//  StudIpPlatform / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Local-only favourite canteen, per Stud.IP account.
//
//  Determines the carousel start page. Stored in UserDefaults keyed by the
//  account hash (not the device), so it survives reinstall and never leaks a
//  device identifier. No cloud sync (a cross-device sync is a separate
//  opt-in feature). Regenerable → removed by "delete all local data".
//

import Foundation

/// Reads/writes the preferred (favourite) canteen for an account.
///
/// `@unchecked Sendable`: the only stored property is a `UserDefaults`, which
/// Apple documents as thread-safe but has not annotated as `Sendable`.
public struct MensaPreferenceRepository: @unchecked Sendable {
    private let defaults: UserDefaults

    /// Creates a repository backed by the given defaults store.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private func key(_ accountHash: String) -> String {
        "feat.mensa.favorite.v1.\(accountHash)"
    }

    /// The favourite canteen for `accountHash`, constrained to `available`.
    ///
    /// Returns the stored favourite only when the user has explicitly set one
    /// and it is still among the institution's canteens. Returns `nil` when no
    /// favourite has been chosen – there is deliberately **no** default
    /// favourite: the order of the institution's canteen IDs is only a display
    /// order, not a preference. A `nil` result lets callers open on the first
    /// location without lighting the favourite indicator.
    public func favoriteCanteenId(accountHash: String, available: [Int]) -> Int? {
        guard !available.isEmpty else { return nil }
        if let stored = self.defaults.object(forKey: self.key(accountHash)) as? Int,
           available.contains(stored) {
            return stored
        }
        return nil
    }

    /// Persists `canteenId` as the favourite for `accountHash`.
    public func setFavoriteCanteenId(_ canteenId: Int, accountHash: String) {
        self.defaults.set(canteenId, forKey: self.key(accountHash))
    }
}
