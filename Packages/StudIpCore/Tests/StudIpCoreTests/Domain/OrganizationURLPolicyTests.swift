//
//  OrganizationURLPolicyTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Scheme rule for organization endpoints: https only, http for local
//  hosts in debug builds.
//

@testable import StudIpCore
import XCTest

final class OrganizationURLPolicyTests: StudIpTestCase {
    func test_https_isAllowed() {
        XCTAssertTrue(OrganizationURLPolicy.isAllowedURL(URL.assert("https://a.example.de/authorize")))
    }

    func test_remoteHttp_isRejected() {
        XCTAssertFalse(OrganizationURLPolicy.isAllowedURL(URL.assert("http://evil.example.de/authorize")))
    }

    func test_otherScheme_isRejected() {
        XCTAssertFalse(OrganizationURLPolicy.isAllowedURL(URL.assert("ftp://a.example.de/")))
    }

    func test_loopbackHosts_areRecognized() {
        for host in ["localhost", "LOCALHOST", "127.0.0.1"] {
            XCTAssertTrue(OrganizationURLPolicy.isLoopbackHost(host), host)
        }
        for host in [
            "::1",
            "mac.local",
            "10.0.0.2",
            "192.168.178.20",
            "172.16.0.1",
            "127.0.0.2",
            "localhost.evil.com",
            "example.de"
        ] {
            XCTAssertFalse(OrganizationURLPolicy.isLoopbackHost(host), host)
        }
    }

    // MARK: - Endpoint consistency

    func test_endpointsOnOneOrigin_areConsistent() {
        XCTAssertTrue(OrganizationURLPolicy.hasConsistentEndpoints(Self.organization()))
        XCTAssertTrue(OrganizationURLPolicy.hasConsistentEndpoints(Self.organization(
            token: "https://STUDIP.example.de:443/dispatch.php/api/oauth2/token"
        )))
    }

    func test_tokenEndpointOnAnotherHost_isInconsistent() {
        XCTAssertFalse(OrganizationURLPolicy.hasConsistentEndpoints(Self.organization(
            token: "https://collector.example.net/token"
        )))
    }

    func test_jsonApiOnAnotherHostOrPort_isInconsistent() {
        XCTAssertFalse(OrganizationURLPolicy.hasConsistentEndpoints(Self.organization(
            jsonApi: "https://api.example.de/jsonapi.php/v1/"
        )))
        XCTAssertFalse(OrganizationURLPolicy.hasConsistentEndpoints(Self.organization(
            jsonApi: "https://studip.example.de:8443/jsonapi.php/v1/"
        )))
    }

    func test_insecureEndpointOrBrokenRedirect_isInconsistent() {
        XCTAssertFalse(OrganizationURLPolicy.hasConsistentEndpoints(Self.organization(
            authorize: "http://studip.example.de/dispatch.php/api/oauth2/authorize"
        )))
        XCTAssertFalse(OrganizationURLPolicy.hasConsistentEndpoints(Self.organization(redirect: "no callback")))
    }

    private static func organization(
        authorize: String = "https://studip.example.de/dispatch.php/api/oauth2/authorize",
        token: String = "https://studip.example.de/dispatch.php/api/oauth2/token",
        jsonApi: String = "https://studip.example.de/jsonapi.php/v1/",
        redirect: String = "de.studapp2.open:/oauth2/callback"
    ) -> Organization {
        Organization(
            id: "probe",
            title: "Probe",
            shortTitle: "P",
            jsonApiBaseUrl: URL.assert(jsonApi),
            oauth2AuthorizeUrl: URL.assert(authorize),
            oauth2TokenUrl: URL.assert(token),
            oauth2ClientId: "1",
            oauth2RedirectUri: redirect,
            oauth2Scopes: ["api"],
            studipVersion: "6.2.0",
            features: []
        )
    }

    func test_localhostHttp_isAllowedInDebugOnly() {
        let url = URL.assert("http://localhost:8032/authorize")
        #if DEBUG
            XCTAssertTrue(OrganizationURLPolicy.isAllowedURL(url))
        #else
            XCTAssertFalse(OrganizationURLPolicy.isAllowedURL(url))
        #endif
    }

    /// Plain http never leaves the device, not even in a debug build.
    func test_lanHttp_isRejectedInEveryBuild() {
        for raw in ["http://192.168.178.20:8062/authorize", "http://mac.local/authorize", "http://10.0.0.2/x"] {
            XCTAssertFalse(OrganizationURLPolicy.isAllowedURL(URL.assert(raw)), raw)
        }
    }

    // MARK: - Issuer of an authorization response (RFC 9207)

    /// Stud.IP sends no `iss`, and the app has no issuer metadata that would
    /// let it insist on one: an answer without it goes through.
    func test_missingIssuer_isNotForeign() {
        for issuer in [nil, "", "   "] as [String?] {
            XCTAssertFalse(
                OrganizationURLPolicy.isForeignIssuer(issuer, for: Self.authorizeUrl),
                String(describing: issuer)
            )
        }
    }

    /// The server the request went to, named with or without a path.
    func test_issuerOfTheSameServer_isAccepted() {
        for issuer in [
            "https://studip.example.de",
            "https://studip.example.de/",
            "https://studip.example.de:443/dispatch.php/api",
            "https://STUDIP.EXAMPLE.DE"
        ] {
            XCTAssertFalse(OrganizationURLPolicy.isForeignIssuer(issuer, for: Self.authorizeUrl), issuer)
        }
    }

    /// Another host, a neighbour on the same domain, another scheme or another
    /// port: all of them are a different server.
    func test_issuerOfAnotherServer_isForeign() {
        for issuer in [
            "https://evil.example",
            "https://sso.studip.example.de",
            "https://studip.example.de.evil.test",
            "http://studip.example.de",
            "https://studip.example.de:8443"
        ] {
            XCTAssertTrue(OrganizationURLPolicy.isForeignIssuer(issuer, for: Self.authorizeUrl), issuer)
        }
    }

    /// An issuer that is no usable absolute URL is refused rather than ignored,
    /// and so is one that hides the real host behind a user part.
    func test_unusableIssuer_isForeign() {
        for issuer in [
            "studip.example.de",
            "/dispatch.php",
            "https://studip.example.de@evil.example",
            "not a url"
        ] {
            XCTAssertTrue(OrganizationURLPolicy.isForeignIssuer(issuer, for: Self.authorizeUrl), issuer)
        }
    }

    func test_sameOrigin_ignoresHostCaseAndTheDefaultPort() {
        for url in [
            "https://studip.example.de/plugins.php/x",
            "https://studip.example.de:443/plugins.php/x",
            "HTTPS://STUDIP.Example.de/plugins.php/x"
        ] {
            XCTAssertTrue(OrganizationURLPolicy.isSameOrigin(URL.assert(url), as: Self.authorizeUrl), url)
        }
    }

    func test_sameOrigin_refusesAnotherPortSchemeHostOrUserPart() {
        for url in [
            "https://studip.example.de:8443/plugins.php/x",
            "http://studip.example.de/plugins.php/x",
            "https://studip.example.de.evil.example/plugins.php/x",
            "https://user@studip.example.de/plugins.php/x",
            "/plugins.php/x"
        ] {
            XCTAssertFalse(OrganizationURLPolicy.isSameOrigin(URL.assert(url), as: Self.authorizeUrl), url)
        }
    }

    func test_webcal_onTheSiteHostAndTheHttpsDefaultPort() {
        for url in [
            "webcal://studip.example.de/dispatch.php/ical/index/k",
            "webcal://studip.example.de:443/dispatch.php/ical/index/k",
            "WEBCAL://Studip.Example.DE/dispatch.php/ical/index/k"
        ] {
            XCTAssertTrue(OrganizationURLPolicy.isWebcalURL(URL.assert(url), of: Self.authorizeUrl), url)
        }
        for url in [
            "webcal://studip.example.de:8443/dispatch.php/ical/index/k",
            "webcal://studip.example.de:80/dispatch.php/ical/index/k",
            "webcal://evil.example/dispatch.php/ical/index/k",
            "webcal://user@studip.example.de/dispatch.php/ical/index/k",
            "https://studip.example.de/dispatch.php/ical/index/k"
        ] {
            XCTAssertFalse(OrganizationURLPolicy.isWebcalURL(URL.assert(url), of: Self.authorizeUrl), url)
        }
    }

    func test_webcalOfASiteBelowAPath_staysInsideIt() {
        let site = URL.assert("https://studip.example.de/studip/jsonapi.php/v1/")
        XCTAssertTrue(OrganizationURLPolicy.isWebcalURL(
            URL.assert("webcal://studip.example.de/studip/dispatch.php/ical/index/k"),
            of: site
        ))
        XCTAssertFalse(OrganizationURLPolicy.isWebcalURL(
            URL.assert("webcal://studip.example.de/dispatch.php/ical/index/k"),
            of: site
        ))
    }

    private static let authorizeUrl = URL.assert(
        "https://studip.example.de/dispatch.php/api/oauth2/authorize"
    )
}
