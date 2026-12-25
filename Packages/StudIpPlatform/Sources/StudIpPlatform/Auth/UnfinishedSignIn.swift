//
//  UnfinishedSignIn.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The sites of sign-ins whose tokens are stored but whose session is not
//  yet. If the app is quit in between, nothing else names those tokens: the
//  next launch finds the sites here, deletes the tokens and revokes them
//  there. Several at once are possible: a sign-in to another site can start
//  before the tokens of a cancelled one are deleted. Public site data only,
//  no token.
//

import Foundation
import StudIpCore

public enum UnfinishedSignIn {
    static let key = "auth.unfinishedSignIn"

    /// The auth service and the connect screen change the list from
    /// different threads.
    private static let lock = NSLock()

    /// The sites whose sign-in was cut short.
    public static func organizations(defaults: UserDefaults = .standard) -> [Organization] {
        guard let data = defaults.data(forKey: self.key) else { return [] }
        let decoder = JSONDecoder()
        if let sites = try? decoder.decode([Organization].self, from: data) { return sites }
        // Earlier versions stored a single site.
        return (try? decoder.decode(Organization.self, from: data)).map { [$0] } ?? []
    }

    /// Called before the tokens of a new sign-in are stored.
    public static func begin(_ organization: Organization, defaults: UserDefaults = .standard) {
        self.update(defaults) { sites in
            sites.removeAll { $0.id == organization.id }
            sites.append(organization)
        }
    }

    /// Called once the session of `orgId` is stored or its tokens are deleted.
    public static func finish(orgId: String, defaults: UserDefaults = .standard) {
        self.update(defaults) { sites in sites.removeAll { $0.id == orgId } }
    }

    private static func update(_ defaults: UserDefaults, _ change: (inout [Organization]) -> Void) {
        self.lock.withLock {
            var sites = self.organizations(defaults: defaults)
            change(&sites)
            defaults.set(sites.isEmpty ? nil : try? JSONEncoder().encode(sites), forKey: self.key)
        }
    }
}
