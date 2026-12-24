//
// GlobalRole+Mapping.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Robust mapping of the wire string to GlobalRole. The base definition
// (`enum` cases) lives in the same module.
//

import Foundation

public extension GlobalRole {
    /// Robust mapping from the wire string (`User.php#getAttributes` →
    /// `permission`). Unknown values fall back to user (defensive:
    /// Stud.IP plugins can set custom role strings – we do not want to
    /// crash the app and prefer rendering minimally-restrictive).
    static func from(rawPermission raw: String) -> GlobalRole {
        GlobalRole(rawValue: raw.lowercased()) ?? .user
    }
}
