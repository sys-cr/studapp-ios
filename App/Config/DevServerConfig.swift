//
// DevServerConfig.swift
// App / Config
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The developer's local Stud.IP, offered on the connect screen of debug
// builds. Address and OAuth client differ from machine to machine, so
// nothing is fixed in the code. They come from the environment of the
// scheme you run:
//
//   STUDIP_BASE_URL_DEV    e.g. http://localhost:8062 (the default of the
//                          shared scheme); plain http only for
//                          localhost / 127.0.0.1, anything else needs https
//                          and no port; an instance below a path is given
//                          with it (https://example.org/studip)
//   OAUTH2_CLIENT_ID_DEV   optional: an OAuth2 public client of that
//                          instance, used only when it has no app-connect
//                          plugin (browser sign-in against the core token
//                          endpoint, no device registration)
//
// With the plugin installed the instance is connected like any other – via
// its discovery. Put your own values into a copy of the scheme (Product →
// Scheme → Manage Schemes → duplicate, "Shared" off) instead of editing the
// shared one. The last values seen are remembered, so the instance stays
// available when the app is started from the home screen instead of from
// Xcode. Release builds never read them.
//
// A real iPhone cannot reach the Mac's localhost, so it needs an https
// address for the test instance; plain http stays limited to the simulator.
//

import Foundation
import StudIpCore

enum DevServerConfig {
    static let baseURLKey = "STUDIP_BASE_URL_DEV"
    static let clientIdKey = "OAUTH2_CLIENT_ID_DEV"

    /// The developer's test instance.
    struct DevServer: Equatable {
        /// Host (and, for localhost, port) and base path of the instance.
        let address: InstanceAddress
        /// Client for an instance without app-connect, if configured.
        let fallbackClientId: String?

        /// Sign-in data for the instance when it has no app-connect plugin:
        /// the core OAuth2 endpoints and the configured client. `nil`
        /// without a client.
        func fallbackOrganization() -> Organization? {
            guard let clientId = self.fallbackClientId else { return nil }
            let base = self.address.baseURL.absoluteString
            guard let jsonApi = URL(string: base + "/jsonapi.php/v1/"),
                  let authorize = URL(string: base + "/dispatch.php/api/oauth2/authorize"),
                  let token = URL(string: base + "/dispatch.php/api/oauth2/token"),
                  let root = URL(string: base + "/")
            else { return nil }
            return Organization(
                id: self.address.id,
                title: "Stud.IP (\(self.address.id))",
                shortTitle: "",
                jsonApiBaseUrl: jsonApi,
                oauth2AuthorizeUrl: authorize,
                oauth2TokenUrl: token,
                oauth2ClientId: clientId,
                oauth2RedirectUri: DiscoveryValidator.redirectUri,
                oauth2Scopes: ["api"],
                studipVersion: "6.0",
                features: ["courses", "files", "messages", "blubber"],
                webHomeUrl: root,
                studIpWebUrl: root
            )
        }
    }

    /// The configured test instance, or `nil` in release builds and when
    /// nothing is configured.
    static var server: DevServer? {
        #if DEBUG
            self.resolve(environment: ProcessInfo.processInfo.environment, defaults: .standard)
        #else
            nil
        #endif
    }

    /// Environment first (and remembered), then the remembered values.
    static func resolve(environment: [String: String], defaults: UserDefaults) -> DevServer? {
        for key in [self.baseURLKey, self.clientIdKey] {
            if let value = environment[key]?.trimmingCharacters(in: .whitespaces), value.isEmpty == false {
                defaults.set(value, forKey: self.storageKey(key))
            }
        }
        guard
            let base = defaults.string(forKey: self.storageKey(self.baseURLKey)),
            let components = URLComponents(string: base),
            let host = components.host?.lowercased(),
            components.query == nil, components.fragment == nil,
            let address = try? InstanceAddress(
                host: host,
                port: components.port,
                basePath: basePath(components.percentEncodedPath),
                allowLoopback: true
            ),
            // The scheme has to be the one the address implies: http only
            // for localhost / 127.0.0.1, https for every other host.
            components.scheme?.lowercased() == address.scheme
        else { return nil }
        let clientId = defaults.string(forKey: self.storageKey(self.clientIdKey))
        return DevServer(address: address, fallbackClientId: clientId?.isEmpty == false ? clientId : nil)
    }

    /// The path of the configured URL without its trailing slash: `""` for
    /// the root, `/studip` for `https://example.org/studip/`.
    private static func basePath(_ path: String) -> String {
        path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    private static func storageKey(_ key: String) -> String {
        "dev.server.\(key)"
    }
}
