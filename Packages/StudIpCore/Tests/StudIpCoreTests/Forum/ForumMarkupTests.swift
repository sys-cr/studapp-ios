//
//  ForumMarkupTests.swift
//  StudIpCoreTests / Forum
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The HTML a reply is sent as, the text a quote takes from a posting, and
//  the comparison that tells whether a reply arrived.
//

@testable import StudIpCore
import XCTest

final class ForumMarkupTests: StudIpTestCase {
    private typealias F = ForumFixtures

    // MARK: - Reply body

    func test_paragraphs_escapeMarkupAndKeepLineStructure() {
        XCTAssertEqual(
            ForumMarkup.paragraphs(fromPlainText: " a <b>\nc & \"d\"\r\n\r\n\n'e' "),
            "<p>a &lt;b&gt;<br>c &amp; &quot;d&quot;</p><p>&#39;e&#39;</p>"
        )
        XCTAssertEqual(ForumMarkup.paragraphs(fromPlainText: " \n "), "")
    }

    func test_quote_escapesNameAndText() {
        XCTAssertEqual(
            ForumMarkup.quote(author: "<i>A</i>", plainText: "x\n<script>"),
            "<blockquote><p><strong>&lt;i&gt;A&lt;/i&gt;:</strong></p><p>x<br>&lt;script&gt;</p></blockquote>"
        )
    }

    func test_replyBody_putsTheQuoteFirst() {
        XCTAssertEqual(ForumMarkup.replyBody(quoting: "<q>", plainText: "ja"), "<q><p>ja</p>")
        XCTAssertEqual(ForumMarkup.replyBody(quoting: nil, plainText: "ja"), "<p>ja</p>")
    }

    // MARK: - Own text

    func test_ownText_dropsNestedQuotes() {
        let html = "<p>Vor</p><blockquote class=\"x\"><p>A:</p><BLOCKQUOTE>tief</BLOCKQUOTE> mehr</blockquote><p>Nach</p>"
        XCTAssertEqual(ForumMarkup.ownText(fromHtml: html), "Vor Nach")
    }

    func test_ownText_ofAPureQuote_isTheWholeText() {
        XCTAssertEqual(ForumMarkup.ownText(fromHtml: "<blockquote>nur Zitat</blockquote>"), "nur Zitat")
    }

    func test_ownText_survivesBrokenMarkup() {
        XCTAssertEqual(ForumMarkup.ownText(fromHtml: "eins</blockquote> zwei"), "eins zwei")
        XCTAssertEqual(ForumMarkup.ownText(fromHtml: "eins<blockquote>zwei"), "eins")
    }

    // MARK: - Tallies

    func test_tallies_leaveOutHiddenPeople_butNeverTheUser() {
        let posting = F.posting("p", reactions: [
            F.reaction("1", emoji: "👍", by: "hidden"),
            F.reaction("2", emoji: "👍", by: "me"),
            F.reaction("3", emoji: "🎉", by: "hidden"),
            F.reaction("4", emoji: "🚀", by: nil)
        ])
        XCTAssertEqual(
            posting.reactionTallies(currentUserId: "me", hiddenUserIds: ["hidden", "me"]),
            [
                ForumReactionTally(emoji: "👍", count: 1, mine: true),
                ForumReactionTally(emoji: "🚀", count: 1, mine: false)
            ]
        )
        XCTAssertEqual(posting.reactionTallies(currentUserId: "me").map(\.count), [2, 1, 1])
    }

    func test_anonymousPosting_isNeverAttributedToAHiddenPerson() {
        let hidden: Set = ["user-other"]
        XCTAssertTrue(F.posting("p").isWritten(byAnyOf: hidden, currentUserId: "me"))
        XCTAssertFalse(F.posting("p", anonymous: true).isWritten(byAnyOf: hidden, currentUserId: "me"))
        XCTAssertFalse(F.posting("p").isWritten(byAnyOf: hidden, currentUserId: "user-other"))
    }

    // MARK: - Arrived replies

    func test_attempt_findsItsPosting_despiteChangedPunctuation() {
        let attempt = ForumReplyAttempt(
            content: "<p>Siehe https://example.org &amp; „Blatt“ :)</p>", parentId: nil, knownPostingIds: ["old"]
        )
        let text = "Siehe https://example.org & \"Blatt\""
        let postings = [
            F.posting("old", author: "me", text: text),
            F.posting("foreign", author: "user-other", text: text),
            F.posting("new", author: "me", text: text)
        ]
        XCTAssertEqual(attempt.arrived(in: postings, currentUserId: "me")?.id, "new")
        XCTAssertNil(attempt.arrived(in: Array(postings.prefix(2)), currentUserId: "me"))
    }

    func test_attempt_ofAnEmojiOnly_isNotMistakenForAnother() {
        let attempt = ForumReplyAttempt(content: "<p>👍</p>", parentId: nil, knownPostingIds: [])
        XCTAssertNil(attempt.arrived(in: [F.posting("a", author: "me", text: "🎉")], currentUserId: "me"))
        XCTAssertNotNil(attempt.arrived(in: [F.posting("a", author: "me", text: "👍")], currentUserId: "me"))
    }

    // MARK: - Web page

    func test_webPage_followsTheVersion() throws {
        let root = try XCTUnwrap(URL(string: "https://hs.example/studip/"))
        func page(_ version: String?) -> String? {
            ForumWebPage.url(courseId: "c1", below: root, studipVersion: version)?.absoluteString
        }
        let old = "https://hs.example/studip/dispatch.php/course/forum/index?cid=c1"
        let new = "https://hs.example/studip/dispatch.php/course/forum/topics?cid=c1"
        XCTAssertEqual(["5.4", "6", "6.0", "6.0.3"].map(page), [old, old, old, old])
        XCTAssertEqual(["6.1", "6.3.alpha-svn", "10.0", "main", nil].map(page), [new, new, new, new, new])
    }
}
