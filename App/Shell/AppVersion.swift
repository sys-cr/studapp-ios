//
//  AppVersion.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The app's own marketing version, read from the app bundle. Kept in the
//  app layer on purpose: the clients that talk to the person's Stud.IP take
//  the value injected (they send it as the anonymous `X-App-Version`
//  header), so the networking modules never reach into the bundle and stay
//  testable.
//

import Foundation

enum AppVersion {
    /// `CFBundleShortVersionString`, e.g. `"1.4.0"`; `"0.0"` when the bundle
    /// names none (the same fallback the Matomo dimension uses).
    nonisolated static var current: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0"
    }
}
