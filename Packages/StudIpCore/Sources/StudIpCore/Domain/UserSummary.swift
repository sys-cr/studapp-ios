//
// UserSummary.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Thin domain type for recipient pickers (composer + replies).
//
// Deliberately separate from UserProfile (one instance per org,
// persisted): UserSummary is a **transient** search result – held in
// ViewModel state, not stored in Core Data. Only the draft of an unfinished
// private chat keeps the chosen people, until it is finished. Tenant
// isolation via `orgId`.
//
// Security note: `formattedName` and `username` are visible Stud.IP
// profile data – not a PII leak, but never write them to logs.
//

import Foundation

/// Thin user profile for the recipient picker.
///
/// Obtainable via `GET /users?filter[search]=…` (see
/// UserSearchRepository). Contains enough to uniquely show a person in
/// a list and to reference them as a JSON:API relation when sending –
/// nothing more.
public struct UserSummary: Hashable, Sendable, Identifiable, Codable {
    /// Stud.IP user ID (JSON:API `id`).
    public let id: String

    /// Institution slug – tenant isolation. A recipient can only be
    /// chosen in the org they exist in.
    public let orgId: String

    /// Login name (e.g. "dev_student"). Helpful to distinguish people
    /// with the same name.
    public let username: String

    /// Server-rendered display name (Stud.IP `getFullName`). Preferred
    /// for UI list display.
    public let formattedName: String

    /// Creates a user summary.
    public init(
        id: String,
        orgId: String,
        username: String,
        formattedName: String
    ) {
        self.id = id
        self.orgId = orgId
        self.username = username
        self.formattedName = formattedName
    }

    /// Maps a UserMeResource (Stud.IP `/users` schema) onto the domain
    /// type. `formattedName` falls back to `"<given> <family>"` if
    /// Stud.IP delivers the pre-rendered value empty (privacy filter);
    /// catches the edge case where the display list would otherwise have
    /// blank-line rows.
    public static func from(
        resource: UserMeResource,
        orgId: String
    ) -> UserSummary {
        let trimmedFormatted = resource.formattedName.trimmingCharacters(in: .whitespaces)
        let combined = [resource.givenName, resource.familyName]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter(\.isNotEmpty)
            .joined(separator: " ")
        let display = trimmedFormatted.isEmpty
            ? (combined.isEmpty ? resource.username : combined)
            : trimmedFormatted

        return UserSummary(
            id: resource.id,
            orgId: orgId,
            username: resource.username,
            formattedName: display
        )
    }
}
