//
//  SessionOrgDirectoryClient.swift
//  StudIpCore / OrgDirectory
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The organisation of the signed-in session. It was built from the
//  instance's discovery when the person connected and is kept, refreshed,
//  in the session's snapshot; the app has no list of its own.
//

import Foundation

/// ``OrgDirectoryClient`` that answers with the organisation stored in the
/// current session – the one the token refresh and every JSON:API client
/// look up by id.
public actor SessionOrgDirectoryClient: OrgDirectoryClient {
    private let sessions: any SessionStateRepository

    /// Reads the session from `sessions`.
    public init(sessions: any SessionStateRepository) {
        self.sessions = sessions
    }

    /// The session's organisation, or none when signed out. A snapshot whose
    /// endpoints do not share one origin is not offered.
    public func fetchOrganizations() async throws -> [Organization] {
        guard let organization = try await self.sessions.loadCurrentSession()?.decodeOrgSnapshot(),
              OrganizationURLPolicy.hasConsistentEndpoints(organization)
        else { return [] }
        return [organization]
    }
}
