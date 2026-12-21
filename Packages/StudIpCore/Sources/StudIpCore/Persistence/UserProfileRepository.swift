//
// UserProfileRepository.swift
// StudIpCore / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Persistence contract for the current user's profile.
// Exactly one record per `orgId`.
//

import Foundation

/// CRUD + tenant isolation for UserProfile records.
///
/// Key: `orgId` (unique). Per organization there can only be **one**
/// user profile (app account = Stud.IP account of this organization).
public protocol UserProfileRepository: Actor {
    /// Stores or replaces the profile for `orgId`.
    func upsert(_ profile: UserProfile) async throws

    /// Reads the currently cached profile (`nil` if never fetched).
    func find(forOrgId orgId: String) async throws -> UserProfile?

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func delete(forOrgId orgId: String) async throws
}
