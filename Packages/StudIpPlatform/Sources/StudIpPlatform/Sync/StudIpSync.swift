//
//  StudIpSync.swift
//  StudIpSync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Background sync via BGTaskScheduler + local notifications.
//  Polling + local notifications, no dedicated server.
//

import Foundation
import StudIpCore

/// Namespace enum for the sync layer.
///
/// `StudIpSync` orchestrates polling pulls via `BGAppRefreshTask` /
/// `BGProcessingTask`, diffs them against local persistence, and fires
/// `UNUserNotificationCenter` notifications on relevant changes.
///
/// ## Architecture rule
///
/// - Imports StudIpJsonApi (pull) and StudIpPersistence (write).
/// - **Never** imports `StudIpUI` or feature modules.
/// - No dedicated server – the app polls.
public enum StudIpSync {
    /// Current package version.
    public static let version = "0.1.0"
}
