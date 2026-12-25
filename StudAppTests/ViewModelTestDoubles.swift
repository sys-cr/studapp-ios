//
//  ViewModelTestDoubles.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  In-memory stand-ins several view-model tests share.
//

import Foundation
import StudIpCore
import StudIpPlatform

actor StubSession: SessionStateRepository {
    private let orgId: String?

    init(orgId: String?) {
        self.orgId = orgId
    }

    func loadCurrentSession() async throws -> SessionState? {
        self.orgId.map {
            SessionState(orgId: $0, loggedInAt: Date(), lastForegroundAt: Date(), orgSnapshot: Data())
        }
    }

    func save(_: SessionState) async throws {}
    func updateLastForegroundAt(_: Date) async throws {}
    func updateLastBackgroundedAt(_: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_: Date) async throws {}
    func clearCurrentSession() async throws {}
}

struct StubUserSearch: UserSearchRepository {
    var onSearch: @Sendable (String) async throws -> [UserSummary] = { _ in [] }
    var onFind: @Sendable (String) async throws -> UserSummary? = { _ in nil }

    func search(query: String, orgId _: String, limit _: Int) async throws -> [UserSummary] {
        try await self.onSearch(query)
    }

    func findById(_ id: String, orgId _: String) async throws -> UserSummary? {
        try await self.onFind(id)
    }
}

extension UserSummary {
    static func stub(_ id: String) -> UserSummary {
        UserSummary(id: id, orgId: "org", username: id, formattedName: "Name \(id)")
    }
}

/// A gate a stub waits at until the test opens it.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if self.isOpen { return }
        await withCheckedContinuation { self.waiting.append($0) }
    }

    func open() {
        self.isOpen = true
        self.waiting.forEach { $0.resume() }
        self.waiting.removeAll()
    }
}

/// A client factory whose requests go to ``CannedServer``.
enum CannedClientFactory {
    static func make(orgId: String) -> JsonApiClientFactory {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CannedServer.self]
        return JsonApiClientFactory(
            orgDirectory: Directory(orgId: orgId),
            authService: SignedInAuth(),
            session: URLSession(configuration: configuration)
        )
    }

    private actor Directory: OrgDirectoryClient {
        private let orgId: String

        init(orgId: String) {
            self.orgId = orgId
        }

        func fetchOrganizations() async throws -> [Organization] {
            [Organization(
                id: self.orgId,
                title: "Uni",
                shortTitle: "",
                jsonApiBaseUrl: URL(string: "https://hs.example/jsonapi.php/v1/")!,
                oauth2AuthorizeUrl: URL(string: "https://hs.example/dispatch.php/api/oauth2/authorize")!,
                oauth2TokenUrl: URL(string: "https://hs.example/jsonapi.php/v1/app-connect/token")!,
                oauth2ClientId: "7",
                oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
                oauth2Scopes: ["api"],
                studipVersion: "6.0",
                features: []
            )]
        }
    }

    private actor SignedInAuth: AuthService {
        private let tokens = OAuth2Tokens(
            accessToken: "tok",
            refreshToken: "ref",
            expiresAt: .distantFuture,
            scope: ["api"]
        )

        func authorize(organization _: Organization) async throws -> OAuth2Tokens {
            self.tokens
        }

        func refresh(for _: String) async throws -> OAuth2Tokens {
            self.tokens
        }

        func currentTokens(for _: String) async throws -> OAuth2Tokens? {
            self.tokens
        }

        func setSessionExpirationHandler(_: SessionExpirationHandler?) {}

        func logout(for _: String) async throws {}
    }
}
