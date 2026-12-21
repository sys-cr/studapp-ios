//
//  SpotlightPreference.swift
//  App / Spotlight
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Whether courses, announcements and recent files appear in the iPhone
//  search. On by default; switching it off empties the app's index.
//

import Foundation

nonisolated enum SpotlightPreference {
    /// `UserDefaults` key, also used by `@AppStorage` in the settings.
    static let key = "privacy.spotlight.enabled"

    /// `true` unless the person switched the iPhone search off.
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: self.key) as? Bool ?? true
    }
}
