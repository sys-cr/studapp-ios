//
// BackgroundSyncIdentifiers.swift
// StudIpPlatform / Sync
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// BGTaskScheduler identifiers. **Single source of truth** for the
// values in `Config/Info.plist`
// (`BGTaskSchedulerPermittedIdentifiers`).
//
// Changing this ALWAYS means: update here AND in `Info.plist` in lockstep,
// otherwise iOS will not register the task and `BGTaskScheduler.submit`
// throws `BGTaskSchedulerErrorDomain.unavailable`.
//

import Foundation

/// Identifiers for BGTaskScheduler tasks. Values are required to match
/// the strings in the app's `Info.plist`.
public enum BackgroundSyncIdentifiers {
    /// Lightweight, short-running refresh task (<= 30 s).
    /// iOS schedules it opportunistically when battery / network / usage
    /// pattern fit – typical frequency: a few times per day (system-driven).
    public static let appRefresh: String = "de.studapp2.open.refresh"
}
