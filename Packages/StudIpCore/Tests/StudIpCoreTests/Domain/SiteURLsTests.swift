//
//  SiteURLsTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Web addresses of a site at the root of its host and of one installed
//  below a path: built below the installation root, and accepted only
//  inside it.
//

@testable import StudIpCore
import XCTest

final class SiteURLsTests: StudIpTestCase {
    private static let rootSite = URL.assert("https://uni.example/")
    private static let pathSite = URL.assert("https://uni.example/studip/")

    // MARK: - Course pages

    func test_coursePage_carriesTheWholeIdAsOneValue() {
        XCTAssertEqual(
            SiteURLs.coursePage("wiki", courseId: "a1b2", below: Self.pathSite)?.absoluteString,
            "https://uni.example/studip/dispatch.php/course/wiki?cid=a1b2"
        )
        XCTAssertEqual(
            SiteURLs.coursePage("wiki", courseId: "a&b=1#c", below: Self.rootSite)?.absoluteString,
            "https://uni.example/dispatch.php/course/wiki?cid=a%26b%3D1%23c"
        )
    }

    // MARK: - Root

    func test_root_isEverythingBeforeTheJsonApi() {
        XCTAssertEqual(
            SiteURLs.root(ofJsonApiBase: URL.assert("https://uni.example/jsonapi.php/v1/"))?.absoluteString,
            "https://uni.example/"
        )
        XCTAssertEqual(
            SiteURLs.root(ofJsonApiBase: URL.assert("https://uni.example/studip/jsonapi.php/v1"))?.absoluteString,
            "https://uni.example/studip/"
        )
        XCTAssertEqual(
            SiteURLs.root(ofJsonApiBase: URL.assert("http://localhost:8032/jsonapi.php/v1/"))?.absoluteString,
            "http://localhost:8032/"
        )
        XCTAssertEqual(
            SiteURLs.root(ofJsonApiBase: URL.assert("https://uni.example/dispatch.php/x"))?.absoluteString,
            "https://uni.example/",
            "a URL without the JSON:API names the root of its host"
        )
    }

    func test_directory_endsInASlash() {
        XCTAssertEqual(
            SiteURLs.directory(URL.assert("https://uni.example/studip"))?.absoluteString,
            "https://uni.example/studip/"
        )
        XCTAssertEqual(SiteURLs.directory(URL.assert("https://uni.example"))?.absoluteString, "https://uni.example/")
        XCTAssertEqual(
            SiteURLs.directory(URL.assert("https://uni.example/studip/?x=1#y"))?.absoluteString,
            "https://uni.example/studip/"
        )
    }

    // MARK: - Building

    func test_page_keepsThePathOfTheInstallation() {
        XCTAssertEqual(
            SiteURLs.page("dispatch.php/course/details?sem_id=c1", below: Self.pathSite)?.absoluteString,
            "https://uni.example/studip/dispatch.php/course/details?sem_id=c1"
        )
        XCTAssertEqual(
            SiteURLs.page("/dispatch.php/course/details", below: Self.pathSite)?.absoluteString,
            "https://uni.example/studip/dispatch.php/course/details",
            "a leading slash does not climb to the host"
        )
        XCTAssertEqual(
            SiteURLs.page("dispatch.php/x", below: URL.assert("https://uni.example/studip"))?.absoluteString,
            "https://uni.example/studip/dispatch.php/x",
            "a root without its trailing slash keeps its last segment"
        )
        XCTAssertEqual(
            SiteURLs.page("dispatch.php/x", below: Self.rootSite)?.absoluteString,
            "https://uni.example/dispatch.php/x"
        )
    }

    func test_page_neverLeavesTheInstallation() {
        for relative in ["../other/dispatch.php", "dispatch.php/../../x", "https://evil.example/x"] {
            XCTAssertNil(SiteURLs.page(relative, below: Self.pathSite), relative)
        }
        XCTAssertEqual(
            SiteURLs.page("//evil.example/x", below: Self.pathSite)?.absoluteString,
            "https://uni.example/studip/evil.example/x",
            "leading slashes are dropped, so no host can be named"
        )
    }

    func test_webcal_keepsThePath_onTheDefaultPortOnly() {
        XCTAssertEqual(
            SiteURLs.webcal("dispatch.php/ical/index/k", below: Self.pathSite)?.absoluteString,
            "webcal://uni.example/studip/dispatch.php/ical/index/k"
        )
        XCTAssertEqual(
            SiteURLs.webcal("dispatch.php/ical/index/k", below: URL.assert("https://uni.example:443/studip/"))?
                .absoluteString,
            "webcal://uni.example/studip/dispatch.php/ical/index/k"
        )
        XCTAssertNil(SiteURLs.webcal("dispatch.php/ical/index/k", below: URL.assert("https://uni.example:8443/")))
        XCTAssertNil(SiteURLs.webcal("dispatch.php/ical/index/k", below: URL.assert("http://uni.example/")))
    }

    // MARK: - Checking

    func test_isPage_acceptsOnlyPagesInsideTheInstallation() {
        for url in [
            "https://uni.example/studip/plugins.php/x",
            "https://uni.example/studip/",
            "https://uni.example/studip",
            "https://UNI.example:443/studip/dispatch.php/x"
        ] {
            XCTAssertTrue(SiteURLs.isPage(URL.assert(url), of: Self.pathSite), url)
        }
        for url in [
            "https://uni.example/plugins.php/x",
            "https://uni.example/other/studip/plugins.php/x",
            "https://uni.example/studipx/plugins.php/x",
            "https://uni.example/studip/../other/plugins.php/x",
            "https://uni.example/studip/%2e%2e/other/plugins.php/x",
            "https://uni.example/studip/./x",
            "https://uni.example:8443/studip/x",
            "http://uni.example/studip/x",
            "https://user@uni.example/studip/x",
            "https://evil.example/studip/x"
        ] {
            XCTAssertFalse(SiteURLs.isPage(URL.assert(url), of: Self.pathSite), url)
        }
    }

    /// Servers disagree on whether an encoded separator or a path parameter
    /// ends a segment, so `..%2Fother` could reach the neighbour on the host.
    func test_isPage_refusesHiddenSeparators_belowAPath() {
        for path in [
            "..%2Fother/plugins.php/x", "..%2fother", "%2e%2e%2Fother", "..%5Cother", "a%5cb",
            "..%252Fother", "%252e%252e/other", "..%25252Fother", "a%255Cb",
            "..;/other/plugins.php/x", "..;x=1/other", "a%3Bb", "a%253bb", "%FF%2Fother"
        ] {
            let url = URL.assert("https://uni.example/studip/" + path)
            XCTAssertFalse(SiteURLs.isPage(url, of: Self.pathSite), path)
        }
        for path in ["wiki/%C3%9Cbung%201", "sendfile.php/100%25.pdf", "x.php?file=a%2Fb;c", "a+b/c~d"] {
            let url = URL.assert("https://uni.example/studip/" + path)
            XCTAssertTrue(SiteURLs.isPage(url, of: Self.pathSite), path)
        }
    }

    func test_isWebcal_refusesHiddenSeparators() {
        let url = URL.assert("webcal://uni.example/studip/..%2Fother/ical/k")
        XCTAssertFalse(SiteURLs.isWebcal(url, of: Self.pathSite))
    }

    func test_isSameSite_holdsTheBasePathOfTheScript() {
        let api = URL.assert("https://uni.example/studip/jsonapi.php/v1/courses?page=1")
        for url in [
            "https://uni.example/studip/jsonapi.php/v1/x", "https://UNI.example:443/studip/dispatch.php/y",
            "https://uni.example/studip"
        ] {
            XCTAssertTrue(SiteURLs.isSameSite(URL.assert(url), as: api), url)
        }
        for url in [
            "https://uni.example/jsonapi.php/v1/x", "https://uni.example/other/jsonapi.php/v1/x",
            "https://uni.example/studip2/jsonapi.php/v1/x", "https://uni.example/studip/../other/x",
            "https://uni.example/studip/..%2Fother/x", "https://evil.example/studip/jsonapi.php/v1/x"
        ] {
            XCTAssertFalse(SiteURLs.isSameSite(URL.assert(url), as: api), url)
        }
        let rootApi = URL.assert("https://uni.example/jsonapi.php/v1/")
        XCTAssertTrue(SiteURLs.isSameSite(URL.assert("https://uni.example/any/page"), as: rootApi))
        XCTAssertFalse(SiteURLs.isSameSite(URL.assert("https://uni.example:8443/any"), as: rootApi))
    }

    func test_isPage_onARootSite_acceptsTheWholeOrigin() {
        XCTAssertTrue(SiteURLs.isPage(URL.assert("https://uni.example/any/page"), of: Self.rootSite))
        XCTAssertTrue(SiteURLs.isPage(URL.assert("https://uni.example"), of: Self.rootSite))
        XCTAssertFalse(SiteURLs.isPage(URL.assert("https://uni.example.evil/any"), of: Self.rootSite))
    }

    func test_isWebcal_holdsTheHostThePortAndThePath() {
        XCTAssertTrue(SiteURLs.isWebcal(
            URL.assert("webcal://uni.example/studip/dispatch.php/ical/index/k"),
            of: Self.pathSite
        ))
        XCTAssertTrue(
            SiteURLs.isWebcal(
                URL.assert("webcal://uni.example:443/studip/dispatch.php/ical/index/k"),
                of: Self.pathSite
            )
        )
        for url in [
            "webcal://uni.example/dispatch.php/ical/index/k",
            "webcal://uni.example/studip/../dispatch.php/ical/index/k",
            "webcal://uni.example:8443/studip/dispatch.php/ical/index/k",
            "webcal://evil.example/studip/dispatch.php/ical/index/k",
            "https://uni.example/studip/dispatch.php/ical/index/k"
        ] {
            XCTAssertFalse(SiteURLs.isWebcal(URL.assert(url), of: Self.pathSite), url)
        }
    }
}
