//
//  SessionStateRepository.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Repository contract for the active session.
//
//  Only the protocol lives here – the Core Data implementation
//  (`CoreDataSessionStateRepository`) is in `StudIpPlatform/Persistence`.
//  The split enables:
//    - Domain tests with in-memory mocks (no Core Data stack)
//    - Future migration to SwiftData without changing domain code
//

import Foundation

/// Persistence contract for exactly **one** SessionState.
///
/// `Actor`-isolated (business logic outside the view layer):
/// concurrent reads + writes run serialized.
public protocol SessionStateRepository: Actor {
    /// Loads the current session, if one exists.
    /// - Returns: `nil` if not logged in.
    /// - Throws: PersistenceError on I/O errors (disk full,
    ///           migration failure, …).
    func loadCurrentSession() async throws -> SessionState?

    /// Stores the given session as the currently active one. An existing
    /// record is replaced (idempotent).
    func save(_ state: SessionState) async throws

    /// Updates only the `lastForegroundAt` stamp on the current session.
    /// Called by the app lifecycle hook (`scenePhase = .active`) so the
    /// cold-start trigger knows the diff between foreground phases.
    func updateLastForegroundAt(_ date: Date) async throws

    /// Updates only the `lastBackgroundedAt` stamp on the current session.
    /// Called on `scenePhase = .background`.
    func updateLastBackgroundedAt(_ date: Date) async throws

    /// Updates only the `lastSessionDidShowHomeAt` stamp – set as soon
    /// as the cold-start home sheet pops up.
    func updateLastSessionDidShowHomeAt(_ date: Date) async throws

    /// Deletes the current session record (logout). Idempotent.
    /// **Important:** only cleans up the session – tokens in the
    /// Keychain must be deleted separately via AuthService.logout(for:).
    func clearCurrentSession() async throws
}
