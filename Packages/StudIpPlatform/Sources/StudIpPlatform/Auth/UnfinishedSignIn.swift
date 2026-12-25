//
//  UnfinishedSignIn.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The site of a sign-in whose tokens are stored but whose session is not
//  yet. If the app is quit in between, nothing else names those tokens: the
//  next launch finds the site here, deletes them and revokes them there.
//  Public site data only, no token.
//

import Foundation
import StudIpCore

public enum UnfinishedSignIn {
    static let key = "auth.unfinishedSignIn"

    /// The site whose sign-in was cut short, if any.
    public static func organization(defaults: UserDefaults = .standard) -> Organization? {
        defaults.data(forKey: self.key).flatMap { try? JSONDecoder().decode(Organization.self, from: $0) }
    }

    /// Called before the tokens of a new sign-in are stored.
    public static func begin(_ organization: Organization, defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(organization), forKey: self.key)
    }

    /// Called once the session is stored.
    public static func finish(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: self.key)
    }

    /// Called once the tokens of `orgId` are deleted.
    static func discard(orgId: String, defaults: UserDefaults = .standard) {
        guard self.organization(defaults: defaults)?.id == orgId else { return }
        self.finish(defaults: defaults)
    }
}
