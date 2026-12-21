//
// UserProfile.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Domain type for the signed-in user's own profile.
//
// Tenant-isolated via `orgId` – one per institution per app installation.
// Logout deletes the record (`PersistenceController.deleteAllData`).
//
// Security: `email` is PII; we never log profile records. Persistence is
// excluded from backups, app-wide.
//

import Foundation

/// Profile of the currently signed-in user (one instance per org).
public struct UserProfile: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id` = Stud.IP user ID.
    public let id: String

    /// Institution slug (tenant isolation).
    public let orgId: String

    /// Login name (e.g. "dev_student").
    public let username: String

    /// Server-rendered display name (`getFullName`). Preferred for UI
    /// list displays.
    public let formattedName: String

    /// First name.
    public let givenName: String

    /// Last name.
    public let familyName: String

    /// Optional name prefix ("Prof. Dr." etc.).
    public let namePrefix: String?

    /// Optional name suffix ("M.Sc." etc.).
    public let nameSuffix: String?

    /// Global Stud.IP role (see GlobalRole).
    public let role: GlobalRole

    /// Visible email address (may be `nil` if the server filtered it –
    /// profile visibility settings).
    public let email: String?

    /// Profile picture from `meta.avatar`. Not stored: it arrives with every
    /// profile refresh, and the initials stand in until then.
    public let avatarURL: URL?

    /// Creates a user profile.
    public init(
        id: String,
        orgId: String,
        username: String,
        formattedName: String,
        givenName: String,
        familyName: String,
        namePrefix: String? = nil,
        nameSuffix: String? = nil,
        role: GlobalRole,
        email: String? = nil,
        avatarURL: URL? = nil
    ) {
        self.id = id
        self.orgId = orgId
        self.username = username
        self.formattedName = formattedName
        self.givenName = givenName
        self.familyName = familyName
        self.namePrefix = namePrefix
        self.nameSuffix = nameSuffix
        self.role = role
        self.email = email
        self.avatarURL = avatarURL
    }

    // MARK: - Convenience

    /// 1- to 2-character initials for the avatar bubble. First-name initial
    /// + last-name initial; if one part is missing, the single available
    /// character; fallback `"?"`. Diacritics are folded to ASCII uppercase,
    /// so "Übung Müller" → "ÜM" renders as "UM" (same folding convention
    /// as Course/monogram).
    public var initials: String {
        let first = Self.firstUppercaseChar(self.givenName)
        let last = Self.firstUppercaseChar(self.familyName)
        let combined = first + last
        if combined.isNotEmpty { return combined }
        // Fallback: first 1–2 uppercase chars from formattedName.
        return Self.firstUppercaseChar(self.formattedName).isEmpty
            ? "?"
            : Self.firstUppercaseChar(self.formattedName)
    }

    private static func firstUppercaseChar(_ string: String) -> String {
        guard let first = string.first else { return "" }
        let folded = String(first).folding(
            options: .diacriticInsensitive,
            locale: Locale(identifier: "en_US_POSIX")
        )
        return folded.uppercased()
    }
}

// MARK: - Mapping from JSON:API

public extension UserProfile {
    /// Builds a UserProfile from the UserMeResource.
    static func from(
        resource: UserMeResource,
        orgId: String
    ) -> UserProfile {
        UserProfile(
            id: resource.id,
            orgId: orgId,
            username: resource.username,
            formattedName: resource.formattedName,
            givenName: resource.givenName,
            familyName: resource.familyName,
            namePrefix: resource.namePrefix.nonEmpty,
            nameSuffix: resource.nameSuffix.nonEmpty,
            role: GlobalRole.from(rawPermission: resource.permission),
            email: resource.email.nonEmpty,
            avatarURL: resource.avatarURL
        )
    }
}

private extension String {
    /// Returns `nil` if the string would be empty after trimming. Stud.IP
    /// server occasionally delivers `""` instead of `null` for unset
    /// profile fields – in the domain we want `nil` so the UI can hide
    /// cleanly.
    var nonEmpty: String? {
        let trimmed = self.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
