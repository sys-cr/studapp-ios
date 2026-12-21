//
//  PersistenceError.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared error type for all repository implementations.
//
//  UI handling honors the rules: clear error messages without stack
//  traces, no PII. The repository throws typed cases that the UI maps
//  to `LocalizedStringKey`. Server / system bodies never land directly
//  in the view.
//

import Foundation

/// Error from the persistence layer (Core Data / in-memory).
public enum PersistenceError: Error, Sendable, Equatable {
    /// Write failed – typically disk-full or filesystem I/O error.
    /// `reason` carries a short class marker, no stack trace.
    case writeFailed(reason: String)

    /// Read failed – typically schema drift after a broken migration.
    case readFailed(reason: String)

    /// Migration between schema versions failed.
    /// Recovery path: delete local data and log in again.
    case migrationFailed(fromVersion: Int, toVersion: Int, reason: String)

    /// Decoder read a record that doesn't match the domain schema
    /// (e.g. corrupt `orgSnapshot` blob). Recovery: delete the record,
    /// the caller intercepts and triggers re-login.
    case schemaDrift(reason: String)

    /// Container could not be opened – typically on the first app start
    /// after an OS update with broken file permissions.
    case containerUnavailable(reason: String)
}
