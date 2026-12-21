//
//  OrgDirectoryClient.swift
//  StudIpCore / OrgDirectory
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Protocol for the source of the organisations the token refresh and the
//  JSON:API clients look up by id. Implementation:
//  SessionOrgDirectoryClient (the organisation of the signed-in session,
//  built from the instance's discovery).
//

import Foundation

/// Returns the institutions the app currently knows.
///
/// Implementations are **`actor`-bound** (business logic lives in the
/// service layer, not in views; and `Strict-Concurrency targeted` per
/// §E3): concurrent reads + caching must be serialized.
///
/// An app run holds exactly one `OrgDirectoryClient` instance; it is
/// injected by the `AppDependencies` container.
public protocol OrgDirectoryClient: Actor {
    /// Returns the current list of known institutions.
    ///
    /// - Throws: OrgDirectoryError for network /
    ///   cache / schema issues. The UI must handle this case gracefully
    ///   (no crash, error state + retry).
    func fetchOrganizations() async throws -> [Organization]
}

/// Errors from the org directory layer.
public enum OrgDirectoryError: Error, Sendable, Equatable {
    /// Source unreachable (offline).
    case networkUnavailable

    /// Received records are structurally invalid (required fields missing,
    /// broken URL format). Mapped from the decoder.
    case schemaViolation(reason: String)
}
