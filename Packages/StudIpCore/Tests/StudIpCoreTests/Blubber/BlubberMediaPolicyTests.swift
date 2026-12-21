// BlubberMediaPolicyTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Chat pictures load only from the institution's own host; image
// sources come from the sanitised body.

@testable import StudIpCore
import XCTest

final class BlubberMediaPolicyTests: StudIpTestCase {
    private let host = "studip.example.org"

    func test_isLoadable_onlyHttpsOnTheInstitutionHost() throws {
        XCTAssertTrue(try BlubberMediaPolicy.isLoadable(
            XCTUnwrap(URL(string: "https://studip.example.org/a.webp")),
            allowedHost: self.host
        ))
        XCTAssertTrue(try BlubberMediaPolicy.isLoadable(
            XCTUnwrap(URL(string: "https://STUDIP.Example.org/a.webp")),
            allowedHost: self.host
        ))
        XCTAssertFalse(try BlubberMediaPolicy.isLoadable(
            XCTUnwrap(URL(string: "http://studip.example.org/a.webp")),
            allowedHost: self.host
        ))
        XCTAssertFalse(try BlubberMediaPolicy.isLoadable(
            XCTUnwrap(URL(string: "https://tracker.example/pixel.gif")),
            allowedHost: self.host
        ))
        XCTAssertFalse(try BlubberMediaPolicy.isLoadable(
            XCTUnwrap(URL(string: "https://studip.example.org.evil.example/a.png")),
            allowedHost: self.host
        ))
        XCTAssertFalse(try BlubberMediaPolicy.isLoadable(
            XCTUnwrap(URL(string: "https://user:pw@studip.example.org/a.png")),
            allowedHost: self.host
        ))
        XCTAssertFalse(try BlubberMediaPolicy.isLoadable(
            XCTUnwrap(URL(string: "https://studip.example.org/a.png")),
            allowedHost: ""
        ))
    }

    func test_imageSources_inOrder_deduplicated_andCapped() {
        let html = """
        Sieh <img src="https://h/a.png"> und <IMG alt="x" src="https://h/b.png?x=1&amp;y=2">
        <img src="https://h/a.png"><img src="https://h/c.png"><img src="https://h/d.png"><img src="https://h/e.png">
        """
        let urls = BlubberMediaPolicy.imageSources(inHtml: html).map(\.absoluteString)
        XCTAssertEqual(urls, ["https://h/a.png", "https://h/b.png?x=1&y=2", "https://h/c.png", "https://h/d.png"])
    }

    func test_imageSources_dropNonHttpsSchemes() {
        let html = #"<img src="de.studapp2.open:/logout"><img src="tel:123"><img src="http://h/a.png"><img src="https://h/ok.png">"#
        XCTAssertEqual(BlubberMediaPolicy.imageSources(inHtml: html).map(\.absoluteString), ["https://h/ok.png"])
    }

    func test_imageSources_emptyWithoutImages() {
        XCTAssertTrue(BlubberMediaPolicy.imageSources(inHtml: "<p>nur Text</p>").isEmpty)
    }

    func test_targetPixelSize_roundsUp() {
        XCTAssertEqual(BlubberMediaPolicy.targetPixelSize(points: 28, scale: 3), 84)
        XCTAssertEqual(BlubberMediaPolicy.targetPixelSize(points: 240.2, scale: 2), 481)
    }

    func test_authorAvatars_readMediumFromIncludedUserMeta() async throws {
        let fixtureURL = try XCTUnwrap(Bundle.module.url(forResource: "blubber-comments-tail", withExtension: "json"))
        let body = try Data(contentsOf: fixtureURL)
        MockURLProtocol.reset()
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!), body) }
        defer { MockURLProtocol.reset() }
        let client = try JsonApiClient(
            baseURL: XCTUnwrap(URL(string: "https://hs.example/jsonapi.php/v1/")),
            tokenProvider: { "tok" },
            session: MockURLProtocol.makeSession()
        )
        let document = try await client.fetch(
            BlubberCommentResource.self,
            at: "blubber-threads/x/comments",
            includes: ["author"]
        )
        let avatars = BlubberComment.authorAvatars(from: document.included)
        XCTAssertEqual(
            avatars["5b2b1b6b2f5e399ea93dc7136a86e835"]?.absoluteString,
            "https://studip.example.org/assets/images/avatars/user/nobody_medium.webp"
        )
        let resource = try XCTUnwrap(document.data.items.first)
        let comment = BlubberComment.from(
            resource,
            orgId: "demo",
            threadId: "x",
            authorNames: [:],
            authorAvatars: avatars
        )
        XCTAssertNotNil(comment.authorAvatarURL)
    }
}
