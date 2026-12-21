//
// GlobalRole+Hierarchy.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Extension to GlobalRole adding the Stud.IP role hierarchy plus
// robust mapping from the wire string.
//
// Background: Stud.IP's `Seminar_Perm::have_perm` compares roles with
// `>=` semantics (see `lib/classes/Seminar_Perm.php`). We mirror that
// here – the app **never** makes local authority decisions (server
// authority for permissions), but the hierarchy is useful to correctly
// hide UI slots (e.g. lecturer-only entries from `dozent` upwards).
//
// The base definition of GlobalRole (`enum` cases) lives in StudIpCore.
//

import Foundation

public extension GlobalRole {
    /// Stud.IP-native ranking: higher = more rights. `root > admin >
    /// dozent > tutor > autor > user`.
    var rank: Int {
        switch self {
        case .root: 60
        case .admin: 50
        case .dozent: 40
        case .tutor: 30
        case .autor: 20
        case .user: 10
        }
    }

    /// `>=` comparison per Stud.IP semantics. "Has at least the rights of".
    func hasAtLeast(_ other: GlobalRole) -> Bool {
        self.rank >= other.rank
    }

    /// Robust mapping from the wire string (`User.php#getAttributes` →
    /// `permission`). Unknown values fall back to user (defensive:
    /// Stud.IP plugins can set custom role strings – we do not want to
    /// crash the app and prefer rendering minimally-restrictive).
    static func from(rawPermission raw: String) -> GlobalRole {
        GlobalRole(rawValue: raw.lowercased()) ?? .user
    }
}
