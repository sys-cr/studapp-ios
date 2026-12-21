//
//  StudIpWebLoginTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A Stud.IP web page opens through a one-time ticket only where the site
//  hands one out for that page; every other case opens the plain link.
//

@testable import StudApp
import XCTest

final class StudIpWebLoginTests: XCTestCase {
    private let webRoot = URL(string: "https://hs.example/")!
    private let page = URL(string: "https://hs.example/dispatch.php/course/details?sem_id=c1")!
    private let ticket = URL(string: "https://hs.example/plugins.php/appconnect/web/enter#t")!

    func test_aPageOfTheSiteOpensThroughTheTicket() async {
        var asked: [String] = []
        let url = await StudIpWebLogin.resolve(self.page, webRoot: self.webRoot) { returnTo in
            asked.append(returnTo)
            return self.ticket
        }
        XCTAssertEqual(url, self.ticket)
        XCTAssertEqual(asked, ["dispatch.php/course/details?sem_id=c1"])
    }

    func test_withoutTicketThePlainLinkOpens() async {
        let url = await StudIpWebLogin.resolve(self.page, webRoot: self.webRoot) { _ in nil }
        XCTAssertEqual(url, self.page)
    }

    func test_aTicketOffTheSiteIsNeverOpened() async {
        let url = await StudIpWebLogin.resolve(self.page, webRoot: self.webRoot) { _ in
            URL(string: "https://elsewhere.example/plugins.php/appconnect/web/enter#t")
        }
        XCTAssertEqual(url, self.page)
    }

    func test_aTicketOnAnotherPortOfTheHostIsNeverOpened() async {
        let url = await StudIpWebLogin.resolve(self.page, webRoot: self.webRoot) { _ in
            URL(string: "https://hs.example:8443/plugins.php/appconnect/web/enter#t")
        }
        XCTAssertEqual(url, self.page)
    }

    func test_aTicketOnTheDefaultPortOrInOtherCaseOpens() async throws {
        for ticket in [
            "https://hs.example:443/plugins.php/appconnect/web/enter#t",
            "https://HS.Example/plugins.php/appconnect/web/enter#t"
        ] {
            let expected = try XCTUnwrap(URL(string: ticket))
            let url = await StudIpWebLogin.resolve(self.page, webRoot: self.webRoot) { _ in expected }
            XCTAssertEqual(url, expected, ticket)
        }
    }

    func test_aLinkOutsideTheSiteIsNotExchanged() async throws {
        let outside = try XCTUnwrap(URL(string: "https://elsewhere.example/dispatch.php/course/details"))
        var asked = false
        let url = await StudIpWebLogin.resolve(outside, webRoot: self.webRoot) { _ in
            asked = true
            return self.ticket
        }
        XCTAssertEqual(url, outside)
        XCTAssertFalse(asked)
    }

    func test_onASiteBelowAPath_onlyATicketInsideItOpens() async throws {
        let root = try XCTUnwrap(URL(string: "https://hs.example/studip/"))
        let page = try XCTUnwrap(URL(string: "https://hs.example/studip/dispatch.php/course/details?sem_id=c1"))
        let inside = try XCTUnwrap(URL(string: "https://hs.example/studip/plugins.php/appconnect/web/enter#t"))
        var returnPath: String?
        let url = await StudIpWebLogin.resolve(page, webRoot: root) { returnTo in
            returnPath = returnTo
            return inside
        }
        XCTAssertEqual(url, inside)
        XCTAssertEqual(returnPath, "dispatch.php/course/details?sem_id=c1")

        for outside in [
            "https://hs.example/plugins.php/appconnect/web/enter#t",
            "https://hs.example/other/plugins.php/appconnect/web/enter#t",
            "https://hs.example/studip/%2e%2e/other/plugins.php/appconnect/web/enter#t"
        ] {
            let ticket = try XCTUnwrap(URL(string: outside))
            let opened = await StudIpWebLogin.resolve(page, webRoot: root) { _ in ticket }
            XCTAssertEqual(opened, page, outside)
        }
    }

    func test_withoutTheFeatureEveryLinkOpensAsItIs() async {
        let url = await StudIpWebLogin.none.signedIn(self.page)
        XCTAssertEqual(url, self.page)
    }
}
