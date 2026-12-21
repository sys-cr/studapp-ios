//
//  StudIpWebLogin.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A page of the Stud.IP web opens signed in where the institution's
//  app-connect plugin hands out one-time web-login tickets; everywhere else
//  the plain link opens and the person signs in in the browser.
//

import StudIpCore
import StudIpPlatform
import SwiftUI

/// Turns a link into the Stud.IP web into one that signs the browser in.
struct StudIpWebLogin {
    let signedIn: @Sendable (URL) async -> URL

    /// Asks the plugin's web-login route, if the discovery announced it, for a
    /// ticket that returns to the page. Any other page, a missing route or a
    /// failure leaves the plain link; a ticket URL outside the institution's
    /// installation (origin and path) is never opened.
    static func live(dependencies: AppDependencies) -> StudIpWebLogin {
        let sessions = dependencies.sessionStateRepository
        let factory = dependencies.jsonApiClientFactory
        return StudIpWebLogin { target in
            guard let session = try? await sessions.loadCurrentSession(),
                  let organization = session.decodeOrgSnapshot(),
                  WebLoginCapability.isEnabled(for: organization),
                  let webRoot = organization.studIpWebRoot
            else { return target }
            return await Self.resolve(target, webRoot: webRoot) { returnTo in
                guard let client = try? await factory.make(forOrgId: session.orgId) else { return nil }
                return await client.webLoginUrl(returnTo: returnTo)
            }
        }
    }

    /// The ticket URL for `target` below `webRoot`, else `target` itself.
    static func resolve(
        _ target: URL,
        webRoot: URL,
        ticket: (String) async -> URL?
    ) async -> URL {
        guard let returnTo = WebLoginCapability.returnPath(for: target, webRoot: webRoot),
              let url = await ticket(returnTo),
              SiteURLs.isPage(url, of: webRoot)
        else { return target }
        return url
    }

    /// No ticket: every link opens as it is.
    static let none = StudIpWebLogin { $0 }
}

extension EnvironmentValues {
    @Entry var studIpWebLogin: StudIpWebLogin = .none
}

/// Opens a Stud.IP web page, signed in where the institution allows it.
@MainActor
struct OpenStudIpWebAction {
    let login: StudIpWebLogin
    let openURL: OpenURLAction

    func callAsFunction(_ url: URL) {
        Task { @MainActor in
            await self.openURL(self.login.signedIn(url))
        }
    }
}
