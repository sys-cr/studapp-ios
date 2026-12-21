//
//  FreshSignIn.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sign-in normally shares Safari's cookie jar, so "open in Stud.IP web"
//  lands already logged in. After an explicit sign-out that shared jar still
//  holds the Stud.IP / Shibboleth session: the next sign-in on a shared
//  device would log in as the previous person without asking. So the first
//  sign-in after a sign-out runs in a private (ephemeral) browser session,
//  where the credentials have to be entered again.
//

import Foundation

/// Remembers that the next sign-in must not reuse a browser session.
public enum FreshSignIn {
    static let key = "auth.freshSignInRequired"

    /// Whether the next sign-in has to start without shared cookies.
    public static func isRequired(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: self.key)
    }

    /// Called on sign-out.
    public static func require(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: self.key)
    }

    /// Called after a successful sign-in.
    public static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: self.key)
    }
}
