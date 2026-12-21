//
// CrossOriginRedirectGuardTests.swift
// StudIpCoreTests / JsonApi
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class CrossOriginRedirectGuardTests: StudIpTestCase {
    private let origin = URL(string: "https://studip.example.org/jsonapi.php/v1/courses")!

    private func request(to url: String) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        return request
    }

    private var original: URLRequest {
        self.request(to: self.origin.absoluteString)
    }

    func test_sameOriginRedirectKeepsCredentials() throws {
        let followed = try XCTUnwrap(CrossOriginRedirectGuard.redirect(
            self.request(to: "https://STUDIP.example.org:443/other"),
            from: self.original
        ))
        XCTAssertEqual(followed.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
    }

    /// A bearer request is not followed to another host at all.
    func test_foreignHostRedirect_ofCredentialedRequest_isRefused() {
        XCTAssertNil(CrossOriginRedirectGuard.redirect(
            self.request(to: "https://cdn.example.net/file.pdf"),
            from: self.original
        ))
    }

    /// A 307/308 keeps method and body: the token endpoint's `refresh_token`
    /// must never be posted to the redirect target.
    func test_foreignHostRedirect_ofPostBody_isRefused() throws {
        var post =
            try URLRequest(url: XCTUnwrap(URL(string: "https://studip.example.org/dispatch.php/api/oauth2/token")))
        post.httpMethod = "POST"
        post.httpBody = Data("grant_type=refresh_token&refresh_token=secret".utf8)
        var redirected = post
        redirected.url = URL(string: "https://evil.example.net/collect")

        XCTAssertNil(CrossOriginRedirectGuard.redirect(redirected, from: post))
    }

    /// An anonymous GET (canteen menu) may still follow, without credentials.
    func test_foreignHostRedirect_ofAnonymousGet_isFollowedWithoutCredentials() throws {
        let anonymous = try URLRequest(url: XCTUnwrap(URL(string: "https://openmensa.org/api/v2/canteens")))
        let followed = try XCTUnwrap(try CrossOriginRedirectGuard.redirect(
            URLRequest(url: XCTUnwrap(URL(string: "https://www.openmensa.org/api/v2/canteens"))),
            from: anonymous
        ))
        XCTAssertNil(followed.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(followed.url?.host, "www.openmensa.org")
    }

    /// Another Stud.IP on the same host must not receive the token, and a
    /// refresh token in a body even less.
    func test_redirectOutOfTheBasePath_isRefusedForSecrets() throws {
        let original = self.request(to: "https://uni.example/studip/jsonapi.php/v1/courses")
        XCTAssertNotNil(CrossOriginRedirectGuard.redirect(
            self.request(to: "https://uni.example/studip/jsonapi.php/v1/courses/"), from: original
        ))
        for target in ["https://uni.example/other/jsonapi.php/v1/courses", "https://uni.example/studip/..%2Fother/x"] {
            XCTAssertNil(CrossOriginRedirectGuard.redirect(self.request(to: target), from: original), target)
        }
        var post = try URLRequest(url: XCTUnwrap(URL(string: "https://uni.example/studip/jsonapi.php/v1/token")))
        post.httpMethod = "POST"
        post.httpBody = Data("refresh_token=secret".utf8)
        var redirected = post
        redirected.url = URL(string: "https://uni.example/other/token")
        XCTAssertNil(CrossOriginRedirectGuard.redirect(redirected, from: post))
    }

    func test_foreignRedirect_dropsTheAppVersion() throws {
        var discovery = try URLRequest(url: XCTUnwrap(URL(string: "https://uni.example/jsonapi.php/v1/discovery")))
        discovery.announceAppVersion("1.4.0")
        var redirected = discovery
        redirected.url = URL(string: "https://www.uni.example/jsonapi.php/v1/discovery")
        let followed = try XCTUnwrap(CrossOriginRedirectGuard.redirect(redirected, from: discovery))
        XCTAssertNil(followed.value(forHTTPHeaderField: "X-App-Version"))
    }

    func test_portOrSchemeChangeCountsAsForeign() throws {
        XCTAssertFalse(try CrossOriginRedirectGuard.isSameOrigin(
            self.origin,
            XCTUnwrap(URL(string: "https://studip.example.org:8443/"))
        ))
        XCTAssertFalse(try CrossOriginRedirectGuard.isSameOrigin(
            self.origin,
            XCTUnwrap(URL(string: "http://studip.example.org/"))
        ))
    }

    func test_hardenedSessionKeepsNoCacheOrCookies() {
        let configuration = URLSession.studAppHardened.configuration
        XCTAssertNil(configuration.urlCache)
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertFalse(configuration.httpShouldSetCookies)
    }
}
