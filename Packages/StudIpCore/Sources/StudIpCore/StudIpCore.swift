//
//  StudIpCore.swift
//  StudIpCore
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  iOS client for Stud.IP 6+.
//  Base namespace, version constant, module-wide primitives.
//

import Foundation

// MARK: - Central domain types

/// Stud.IP role at the global level (from `/users/me.perms`).
public enum GlobalRole: String, Codable, Sendable, CaseIterable {
    case root, admin, dozent, tutor, autor, user
}
