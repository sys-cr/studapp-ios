//
//  StudIpPersistence.swift
//  StudIpPersistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data persistence layer of the app.
//  Persistence: Core Data + Room, local only (no iCloud sync).
//

import Foundation
import StudIpCore

/// Namespace enum for the persistence layer.
///
/// `StudIpPersistence` encapsulates the Core Data stack (`NSPersistentContainer`),
/// entity mapping to the domain models from StudIpCore, and all
/// read/write operations on local data.
///
/// ## Architecture rule
///
/// - Knows **nothing** about the Stud.IP API (`StudIpJsonApi`).
/// - Knows **nothing** about UI (`StudIpUI`).
/// - Called by `StudIpSync` to persist pull results locally.
/// - Core Data, no SwiftData.
public enum StudIpPersistence {
    /// Current package version.
    public static let version = "0.1.0"
}
