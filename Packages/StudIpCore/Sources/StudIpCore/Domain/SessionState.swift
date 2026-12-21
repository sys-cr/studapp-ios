//
//  SessionState.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Domain representation of the currently active session.
//
//  One session = one signed-in institution (tenant isolation: exactly
//  one `SessionState` at a time). The record lives in Core Data
//  (StudIpPlatform/Persistence), but is defined here as a platform-neutral
//  domain struct, so the domain layer has no Core Data knowledge.
//
//  The restart/foreground fields drive the **cold-start home trigger**
//  (building block F-1b): when the user returns with an active session
//  and more than 30 min have passed since the last foreground phase,
//  the app automatically opens the home widget layout – so the ad slot
//  gets one impression per session start.
//

import Foundation

/// Currently active login session.
///
/// At most **one** `SessionState` is active. Parallel sign-ins at several
/// institutions are not supported.
public struct SessionState: Hashable, Sendable, Codable {
    // MARK: - Identification

    /// Slug of the signed-in institution (`Organization.id`). Also the
    /// service name in the keychain for the tokens.
    public let orgId: String

    /// `sub` claim from the `id_token` if the OAuth server delivers one.
    /// Stud.IP 6.2 is OAuth-2.0-only without `id_token` → mostly `nil`.
    public let subClaim: String?

    // MARK: - Lifecycle stamps

    /// When the user signed in (fresh OAuth browser flow).
    public let loggedInAt: Date

    /// Last switch into the foreground (app opened/active). Set to `Date`
    /// on login and updated by the app layer on `scenePhase = .active`.
    public var lastForegroundAt: Date

    /// Last switch into the background (home button pressed etc.).
    /// `nil` as long as the session chain has never been suspended.
    public var lastBackgroundedAt: Date?

    /// When the home widget layout was last opened **automatically** on
    /// cold start. Used for the 30-min threshold comparison so warm
    /// restarts shortly after backgrounding do not intrusively open
    /// home. Set by the main-tab bootstrap when it shows home.
    public var lastSessionDidShowHomeAt: Date?

    // MARK: - Org snapshot (offline-start cache)

    /// JSON-encoded snapshot of the `Organization` used to sign in.
    /// Lets the app jump directly into MainTabView on cold start without
    /// asking the `OrgDirectoryClient` again.
    public let orgSnapshot: Data

    // MARK: - Init

    /// Creates a session state.
    public init(
        orgId: String,
        subClaim: String? = nil,
        loggedInAt: Date,
        lastForegroundAt: Date,
        lastBackgroundedAt: Date? = nil,
        lastSessionDidShowHomeAt: Date? = nil,
        orgSnapshot: Data
    ) {
        self.orgId = orgId
        self.subClaim = subClaim
        self.loggedInAt = loggedInAt
        self.lastForegroundAt = lastForegroundAt
        self.lastBackgroundedAt = lastBackgroundedAt
        self.lastSessionDidShowHomeAt = lastSessionDidShowHomeAt
        self.orgSnapshot = orgSnapshot
    }

    // MARK: - Convenience

    /// Decodes `orgSnapshot` back into an Organization.
    /// Returns `nil` on decode errors (schema drift) – the caller must
    /// then perform a fresh fetch via the `OrgDirectoryClient`.
    public func decodeOrgSnapshot() -> Organization? {
        try? JSONDecoder().decode(Organization.self, from: self.orgSnapshot)
    }

    /// Returns a copy with the org snapshot replaced by a re-encoded
    /// `organization`, preserving every lifecycle field (login/foreground
    /// stamps, `subClaim`). Used to refresh the cached org record for an
    /// existing session when the directory reports changes (canteen list,
    /// campus links, Stud.IP web URL, branding) without forcing a re-login.
    public func withUpdatedOrgSnapshot(_ organization: Organization) throws -> SessionState {
        try SessionState(
            orgId: self.orgId,
            subClaim: self.subClaim,
            loggedInAt: self.loggedInAt,
            lastForegroundAt: self.lastForegroundAt,
            lastBackgroundedAt: self.lastBackgroundedAt,
            lastSessionDidShowHomeAt: self.lastSessionDidShowHomeAt,
            orgSnapshot: JSONEncoder().encode(organization)
        )
    }

    /// Creates a fresh SessionState from an Organization right after a
    /// successful login.
    public static func fresh(
        from organization: Organization,
        subClaim: String?,
        now: Date = Date()
    ) throws -> SessionState {
        let snapshot = try JSONEncoder().encode(organization)
        return SessionState(
            orgId: organization.id,
            subClaim: subClaim,
            loggedInAt: now,
            lastForegroundAt: now,
            lastBackgroundedAt: nil,
            lastSessionDidShowHomeAt: nil,
            orgSnapshot: snapshot
        )
    }
}
