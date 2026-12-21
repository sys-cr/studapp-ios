//
//  CoursewareRichTextTests.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Splitting `text` blocks at images, internal image detection, the length
//  limit before parsing, plus id rules and the web address of a page.
//

@testable import StudIpCore
import XCTest

final class CoursewareRichTextTests: StudIpTestCase {
    private let fileId = "c86a2f0fcf5e9418296413f3d37aa5e5"
    private let host = "studip.example.org"

    private func src(host: String = "studip.example.org", path: String = "/sendfile.php", id: String? = nil) -> String {
        "https://\(host)\(path)?force_download=1&amp;type=0&amp;file_id=\(id ?? self.fileId)&amp;file_name=d.png"
    }

    // MARK: - Image detection

    func test_internalImage_onOwnHost_withEscapedQuery() {
        let src = CoursewareHtmlSplitter.decodeEntities(self.src())
        XCTAssertEqual(CoursewareImageSource.internalFileId(src, instanceHost: self.host), self.fileId)
        XCTAssertEqual(
            CoursewareImageSource
                .internalFileId("/studip/sendfile.php?file_id=\(self.fileId)", instanceHost: self.host),
            self.fileId
        )
    }

    func test_imagesElsewhere_orWithBadIds_areExternal() {
        let cases = [
            "https://evil.example/sendfile.php?file_id=\(self.fileId)",
            "https://studip.example.org.evil.example/sendfile.php?file_id=\(self.fileId)",
            "https://studip.example.org/other.php?file_id=\(self.fileId)",
            "https://studip.example.org/sendfile.php?file_id=../users/me",
            "https://studip.example.org/sendfile.php?file_id=\(self.fileId.uppercased())",
            "https://studip.example.org/sendfile.php?file_id=\(self.fileId)&file_id=\(self.fileId)",
            "javascript://studip.example.org/sendfile.php?file_id=\(self.fileId)"
        ]
        for src in cases {
            XCTAssertNil(CoursewareImageSource.internalFileId(src, instanceHost: self.host), src)
        }
    }

    /// Stud.IP's editor also writes the address relative to the instance's
    /// base URL, without a leading slash.
    func test_relativeImage_withoutLeadingSlash_isInternal() {
        let relative = "sendfile.php?type=0&file_id=\(self.fileId)&file_name=Aufbau_Courseware.png"
        XCTAssertEqual(CoursewareImageSource.internalFileId(relative, instanceHost: self.host), self.fileId)
        XCTAssertEqual(
            CoursewareImageSource.internalFileId("studip/sendfile.php?file_id=\(self.fileId)", instanceHost: self.host),
            self.fileId
        )
        for src in [
            "//evil.example/sendfile.php?file_id=\(self.fileId)",
            "data:sendfile.php?file_id=\(self.fileId)",
            "notsendfile.php?file_id=\(self.fileId)"
        ] {
            XCTAssertNil(CoursewareImageSource.internalFileId(src, instanceHost: self.host), src)
        }
    }

    /// Recorded tutorial content: `alt` repeats the download address; it is
    /// no caption, so VoiceOver falls back to the file name.
    func test_altRepeatingTheAddress_isDropped() {
        let relative = "sendfile.php?type=0&amp;file_id=\(self.fileId)&amp;file_name=Aufbau_Courseware.png"
        let html = "<p><img src=\"https://\(self.host)/\(relative)\" alt=\"\(relative)\"></p>"
            + "<p><img src=\"\(relative)\" alt=\"\(relative)\"></p>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.segments, [
            .image(CoursewareImage(fileId: self.fileId, alt: "")),
            .image(CoursewareImage(fileId: self.fileId, alt: ""))
        ])
    }

    func test_caption_keepsDescriptions_andDropsAddressesAndPaths() {
        let src = "https://studip.example.org/sendfile.php?file_id=\(self.fileId)&file_name=a.png"
        XCTAssertEqual(CoursewareImageSource.caption(alt: " Aufbau der Courseware ", src: src), "Aufbau der Courseware")
        XCTAssertEqual(CoursewareImageSource.caption(alt: "Diagramm", src: src), "Diagramm")
        XCTAssertEqual(
            CoursewareImageSource.caption(alt: "Version 2.0 im Überblick", src: src),
            "Version 2.0 im Überblick"
        )
        for alt in [
            src,
            "a.png",
            "Aufbau_Courseware.png",
            "/images/aufbau.png",
            "C:\\Bilder\\a",
            "https://x.example/a"
        ] {
            XCTAssertEqual(CoursewareImageSource.caption(alt: alt, src: src), "", alt)
        }
    }

    // MARK: - Splitting

    func test_recordedText_splitsAroundTheImage_andKeepsTheTable() {
        let html = "<!--HTML--><h2>Definition</h2><p>Vorher</p><p><img src=\"\(self.src())\" alt=\"Diagramm\" /></p>"
            + "<p>Nachher</p><table><tr><td>Eingabe</td></tr></table>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.segments.count, 3)
        guard case let .html(before) = rich.segments[0], case let .image(image) = rich.segments[1],
              case let .html(after) = rich.segments[2]
        else { return XCTFail("html, image, html expected: \(rich.segments)") }
        XCTAssertTrue(before.contains("Vorher"))
        XCTAssertFalse(before.contains("<img"))
        XCTAssertEqual(image, CoursewareImage(fileId: self.fileId, alt: "Diagramm"))
        XCTAssertTrue(after.contains("Nachher"))
        XCTAssertTrue(after.contains("<table>"))
        XCTAssertFalse(rich.isTruncated)
    }

    func test_imageInsideParagraph_closesAndReopensTheParagraph() {
        let html = "<p class=\"x\">eins <img src=\"\(self.src())\"> zwei</p>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.segments, [
            .html("<p class=\"x\">eins </p>"),
            .image(CoursewareImage(fileId: self.fileId, alt: "")),
            .html("<p class=\"x\"> zwei</p>")
        ])
    }

    func test_imagesInTablesAndLists_followAfterTheBlock() {
        let html = "<ul><li>a<img src=\"\(self.src())\" alt=\"in Liste\"></li></ul><p>Text</p>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.segments.count, 2)
        guard case let .html(text) = rich.segments[0] else { return XCTFail("html first") }
        XCTAssertFalse(text.contains("<img"))
        XCTAssertEqual(rich.segments[1], .image(CoursewareImage(fileId: self.fileId, alt: "in Liste")))
    }

    /// Recorded tutorial layout ("Blöcke – Dokument"): picture in the left
    /// cell, text in the right one. The cells become plain blocks, the
    /// picture stays in place, no empty table is left behind.
    func test_layoutTable_withPictureLeftAndTextRight_isStackedInReadingOrder() {
        let html = "<p>Davor</p><table style=\"width:100%\"><tbody><tr>"
            + "<td style=\"width:30%\"><img src=\"\(self.src())\" alt=\"Dokument-Block\"></td>"
            + "<td><p>Rechts daneben steht der Text.</p></td></tr></tbody></table><p>Danach</p>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.segments.count, 3)
        guard case let .html(before) = rich.segments[0], case let .image(image) = rich.segments[1],
              case let .html(after) = rich.segments[2]
        else { return XCTFail("html, image, html expected: \(rich.segments)") }
        XCTAssertTrue(before.contains("Davor"))
        XCTAssertEqual(image, CoursewareImage(fileId: self.fileId, alt: "Dokument-Block"))
        XCTAssertTrue(after.contains("Rechts daneben steht der Text."))
        XCTAssertTrue(after.contains("Danach"))
        for segment in rich.segments {
            guard case let .html(html) = segment else { continue }
            XCTAssertFalse(html.contains("<table"), html)
            XCTAssertFalse(html.contains("<td"), html)
            XCTAssertFalse(html.contains("<img"), html)
        }
    }

    func test_layoutTable_pictureFirstInBlock_comesFirst() {
        let html = "<table><tr><td><img src=\"\(self.src())\"></td><td>Text</td></tr></table>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.segments.first, .image(CoursewareImage(fileId: self.fileId, alt: "")))
        XCTAssertEqual(rich.segments.count, 2)
        guard case let .html(text) = rich.segments.last else { return XCTFail("html last") }
        XCTAssertTrue(text.contains("Text"))
        XCTAssertFalse(text.contains("<table"))
    }

    /// A data table (header cells, or more columns than a layout uses)
    /// keeps its layout; its picture still follows after the block.
    func test_dataTables_keepTheirLayout() {
        let picture = "<img src=\"\(self.src())\">"
        let tables = [
            "<table><tr><th>Bild</th><th>Text</th></tr><tr><td>\(picture)</td><td>a</td></tr></table>",
            "<table><thead><tr><td>Bild</td></tr></thead><tbody><tr><td>\(picture)</td></tr></tbody></table>",
            "<table><tr><td>\(picture)</td><td>a</td><td>b</td><td>c</td></tr></table>"
        ]
        for html in tables {
            let rich = CoursewareRichText.parse(html, instanceHost: self.host)
            XCTAssertEqual(rich.segments.count, 2, html)
            guard case let .html(table) = rich.segments.first else { return XCTFail("html first: \(html)") }
            XCTAssertTrue(table.contains("<table>"), table)
            XCTAssertTrue(table.contains("<td>"), table)
            XCTAssertEqual(rich.segments.last, .image(CoursewareImage(fileId: self.fileId, alt: "")), html)
        }
    }

    func test_tablesOfTextAlone_areUnchanged() {
        let html = "<table><tr><td>Name</td><td>Wert</td></tr></table>"
        XCTAssertEqual(CoursewareLayoutTable.unwrap(html), html)
    }

    /// Only the layout table is rewritten; a data table nested in it stays.
    func test_nestedDataTable_insideLayoutTable_staysATable() {
        let html = "<table><tr><td><img src=\"x.png\"></td><td>"
            + "<table><tr><th>A</th></tr><tr><td>1</td></tr></table></td></tr></table>"
        XCTAssertEqual(
            CoursewareLayoutTable.unwrap(html),
            "<div><div><div><img src=\"x.png\"></div><div>"
                + "<table><tr><th>A</th></tr><tr><td>1</td></tr></table></div></div></div>"
        )
    }

    func test_externalImage_isOnlyALink_andUnsafeOnesHaveNone() {
        let rich = CoursewareRichText.parse(
            "<p><img src=\"https://cdn.example/tracker.gif\" alt=\"A\"><img src=\"http://cdn.example/x.png\"></p>",
            instanceHost: self.host
        )
        XCTAssertEqual(rich.segments, [
            .externalImage(url: URL(string: "https://cdn.example/tracker.gif"), alt: "A"),
            .externalImage(url: nil, alt: "")
        ])
    }

    func test_scriptsAndHandlers_areSanitizedBeforeSplitting() {
        let rich = CoursewareRichText.parse(
            "<p onclick=\"x()\">a<script>alert(1)</script></p>",
            instanceHost: self.host
        )
        guard case let .html(html) = rich.segments.first else { return XCTFail("html expected") }
        XCTAssertFalse(html.contains("script"))
        XCTAssertFalse(html.contains("onclick"))
    }

    func test_lengthLimit_appliesBeforeParsing() {
        let huge = "<p>" + String(repeating: "x", count: HtmlBodySanitizer.maxInputLength + 10) + "</p>"
        let rich = CoursewareRichText.parse(huge, instanceHost: self.host)
        XCTAssertTrue(rich.isTruncated)
        let length = rich.segments.reduce(0) { total, segment in
            if case let .html(html) = segment { return total + html.count }
            return total
        }
        XCTAssertLessThanOrEqual(length, HtmlBodySanitizer.maxInputLength + 8)
    }

    func test_whitespaceOnlyPieces_areDropped() {
        let rich = CoursewareRichText.parse("<p> </p><img src=\"\(self.src())\"><p>\n</p>", instanceHost: self.host)
        XCTAssertEqual(rich.segments, [.image(CoursewareImage(fileId: self.fileId, alt: ""))])
    }

    // MARK: - Ids

    func test_numericIds() {
        XCTAssertTrue(CoursewareIds.isValidNumeric("1"))
        XCTAssertTrue(CoursewareIds.isValidNumeric("123456789012345678"))
        for bad in ["", "1234567890123456789", "..", "1/2", "%2F", "1 ", "-1", "١٢", "１", "1e3", "0x1"] {
            XCTAssertFalse(CoursewareIds.isValidNumeric(bad), bad)
        }
    }

    func test_fileIds() {
        XCTAssertTrue(CoursewareIds.isValidFileId(self.fileId))
        for bad in [
            String(self.fileId.dropLast()),
            self.fileId.uppercased(),
            "../users/me",
            self.fileId + "0",
            String(repeating: "g", count: 32),
            String(repeating: "ä", count: 16)
        ] {
            XCTAssertFalse(CoursewareIds.isValidFileId(bad), bad)
        }
    }

    // MARK: - Web address

    func test_webLink_pointsAtThePage() {
        let url = CoursewareWebLink.page(
            webRoot: URL(string: "https://studip.example.org/"),
            courseId: CoursewareFixtures.courseId,
            unitId: "1",
            elementId: "9"
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://studip.example.org/dispatch.php/course/courseware/courseware/1?cid=a07535cf2f8a72df33c12ddfa4b53dde#/structural_element/9"
        )
    }

    func test_webLink_keepsASubpathRoot_andRefusesBadInput() {
        let url = CoursewareWebLink.page(
            webRoot: URL(string: "https://h.example/studip"),
            courseId: "abc",
            unitId: "2",
            elementId: nil
        )
        XCTAssertEqual(
            url?.absoluteString,
            "https://h.example/studip/dispatch.php/course/courseware/courseware/2?cid=abc"
        )
        XCTAssertNil(CoursewareWebLink.page(
            webRoot: URL(string: "https://h.example/"),
            courseId: "a/b",
            unitId: "2",
            elementId: nil
        ))
        XCTAssertNil(CoursewareWebLink.page(
            webRoot: URL(string: "https://h.example/"),
            courseId: "abc",
            unitId: "../2",
            elementId: nil
        ))
        XCTAssertNil(CoursewareWebLink.page(
            webRoot: URL(string: "https://h.example/"),
            courseId: "abc",
            unitId: "2",
            elementId: "x"
        ))
        XCTAssertNil(CoursewareWebLink.page(
            webRoot: URL(string: "javascript:alert(1)"),
            courseId: "abc",
            unitId: "2",
            elementId: nil
        ))
        XCTAssertNil(CoursewareWebLink.page(webRoot: nil, courseId: "abc", unitId: "2", elementId: nil))
    }
}
