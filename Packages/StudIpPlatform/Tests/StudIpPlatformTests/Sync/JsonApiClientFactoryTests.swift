//
//  JsonApiClientFactoryTests.swift
//  StudIpPlatform / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// `make` suspends while the directory answers. Concurrent callers for
//  the same org share one build rather than building one client each –
//  each with its own user-id cache, and all but the last one dropped from
//  the factory.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class JsonApiClientFactoryTests: XCTestCase {
    private static let org = Organization(
        id: "test-org",
        title: "Testhochschule",
        shortTitle: "TEST",
        jsonApiBaseUrl: URL(string: "https://example.org/jsonapi.php/v1/")!,
        oauth2AuthorizeUrl: URL(string: "https://example.org/oauth2/authorize")!,
        oauth2TokenUrl: URL(string: "https://example.org/oauth2/token")!,
        oauth2ClientId: "test-client",
        oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
        oauth2Scopes: ["openid"],
        studipVersion: "6.2.0",
        features: ["courses"]
    )

    /// Directory that answers only after every caller has asked.
    private actor SlowDirectory: OrgDirectoryClient {
        private(set) var fetches = 0

        func fetchOrganizations() async throws -> [Organization] {
            self.fetches += 1
            try await Task.sleep(for: .milliseconds(100))
            return [JsonApiClientFactoryTests.org]
        }
    }

    private func makeFactory(_ directory: SlowDirectory) -> JsonApiClientFactory {
        JsonApiClientFactory(
            orgDirectory: directory,
            authService: OAuth2AuthService(
                storage: InMemoryTokenStorage(),
                configurationProvider: { _ in try OAuth2Configuration(organization: Self.org) }
            )
        )
    }

    func test_make_concurrentCallers_shareOneBuild() async throws {
        let directory = SlowDirectory()
        let factory = self.makeFactory(directory)

        let clients = try await withThrowingTaskGroup(of: JsonApiClient.self) { group in
            for _ in 0 ..< 5 {
                group.addTask { try await factory.make(forOrgId: Self.org.id) }
            }
            return try await group.reduce(into: [JsonApiClient]()) { $0.append($1) }
        }

        let fetches = await directory.fetches
        XCTAssertEqual(fetches, 1, "one directory round trip for all callers")
        XCTAssertEqual(Set(clients.map(ObjectIdentifier.init)).count, 1, "every caller gets the same client")
    }

    /// A build that was running when the session ended is not cached for the
    /// next account.
    func test_invalidate_duringBuild_doesNotCacheTheStaleClient() async throws {
        let directory = SlowDirectory()
        let factory = self.makeFactory(directory)

        async let stale = factory.make(forOrgId: Self.org.id)
        try await Task.sleep(for: .milliseconds(20))
        await factory.invalidate()
        let first = try await stale
        let next = try await factory.make(forOrgId: Self.org.id)

        XCTAssertFalse(first === next)
    }
}
