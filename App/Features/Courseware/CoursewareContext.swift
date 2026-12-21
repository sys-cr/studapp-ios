//
//  CoursewareContext.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What every Courseware screen of one course needs to know about the
//  session: the institution, its JSON:API and web root, and whether the
//  Blubber chat is offered. Resolved once by the course detail card.
//

import Foundation
import StudIpCore
import StudIpPlatform

/// Session facts for the Courseware screens of one course.
struct CoursewareContext: Hashable {
    let orgId: String
    let courseId: String
    let jsonApiBaseUrl: URL
    /// The institution's Stud.IP web root; `nil` hides every web jump.
    let webRoot: URL?
    /// The Blubber chat is offered (registry `blubber`).
    let offersBlubber: Bool

    /// Host of the instance; only images there count as internal.
    var instanceHost: String? {
        self.jsonApiBaseUrl.host
    }

    /// The page in the Stud.IP web (default browser, no token).
    func webURL(unitId: String, elementId: String?) -> URL? {
        CoursewareWebLink.page(webRoot: self.webRoot, courseId: self.courseId, unitId: unitId, elementId: elementId)
    }

    /// The context of the signed-in session, or `nil` when the institution
    /// does not offer Courseware – then nothing is shown and nothing asked.
    static func resolve(courseId: String, sessions: any SessionStateRepository) async -> CoursewareContext? {
        guard let session = try? await sessions.loadCurrentSession(),
              let organization = session.decodeOrgSnapshot(),
              CoursewareCapability.isEnabled(for: organization)
        else { return nil }
        return CoursewareContext(
            orgId: session.orgId,
            courseId: courseId,
            jsonApiBaseUrl: organization.jsonApiBaseUrl,
            webRoot: organization.studIpWebRoot,
            offersBlubber: BlubberCapability.isEnabled(for: organization)
        )
    }
}

/// Where the course detail card leads.
enum CoursewareEntry: Hashable {
    /// Several units: the list.
    case units(CoursewareContext)
    /// Exactly one unit: straight into it.
    case unit(CoursewareContext, CoursewareUnit)
}
