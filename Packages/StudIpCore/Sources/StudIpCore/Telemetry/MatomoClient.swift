//
// MatomoClient.swift
// StudIpCore / Telemetry
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Platform-neutral contract for the telemetry client. Implementations
// live in `StudIpPlatform`:
//   - MatomoMockClient – in-memory buffer + os_log, no network (wired
//     in the app).
//   - MatomoHttpClient – generic HTTP client for a Matomo tracker whose
//     URL is supplied by the caller; no URL is compiled into the app.
//
// Privacy constraints:
//   – no external tracking SDKs, no ad IDs;
//   – no PII in event payloads (see the forbidden list in MatomoEvent);
//   – logger uses `privacy: .public` for event content only when the
//     values come from the typed allowlist.
//
// Opt-in / opt-out: Matomo's default is opt-out (default on, legitimate
// interest). The app deviates and uses **opt-in** (default off) –
// privacy by design. The settings toggle logic lives in `SettingsView`;
// the client reads the state via `setEnabled(_:)` (one hook, no implicit
// assumption).
//

import Foundation

/// Telemetry client that sends allowlisted, PII-free events only while the user has opted in.
public protocol MatomoClient: Actor {
    /// Toggles sending globally on / off. The default state is set by app
    /// bootstrap (`UserDefaults.standard.bool(forKey:
    /// "analytics.matomo.enabled")`); the user can change it at any time
    /// in settings.
    func setEnabled(_ enabled: Bool) async

    /// Sets the custom dimensions (`cd1 = org_id`, `cd2 = app_version`).
    /// Typically set after a successful login (orgId) and on app start
    /// (appVersion); on logout `orgId == nil` is set (anonymous pre-login
    /// phase).
    func setDimensions(_ dimensions: MatomoDimensions) async

    /// Tracks an event. No-op if `setEnabled(false)` was last called.
    /// Implementations may queue / batch events – callers do not expect
    /// synchronous sending.
    func track(_ event: MatomoEvent) async
}
