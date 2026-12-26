//
//  CoursewareRichTextTests.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Rewriting the images of `text` blocks, internal image detection, the length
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
        let src = CoursewareHtmlImages.decodeEntities(self.src())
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
        XCTAssertEqual(rich.images, [CoursewareImage(fileId: self.fileId, alt: "")])
        XCTAssertFalse(rich.html.contains("alt=\"sendfile"), rich.html)
        XCTAssertEqual(rich.html.components(separatedBy: "src=\"\(self.placeholder)\"").count, 3, rich.html)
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

    // MARK: - Images in place

    private var placeholder: String {
        "studapp-file:\(self.fileId)"
    }

    func test_recordedText_keepsTheImageInPlace_withAPlaceholderSource() throws {
        let html = "<!--HTML--><h2>Definition</h2><p>Vorher</p><p><img src=\"\(self.src())\" alt=\"Diagramm\" /></p>"
            + "<p>Nachher</p><table><tr><td>Eingabe</td></tr></table>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.images, [CoursewareImage(fileId: self.fileId, alt: "Diagramm")])
        let before = try XCTUnwrap(rich.html.range(of: "Vorher"))
        let image = try XCTUnwrap(rich.html.range(of: "src=\"\(self.placeholder)\""))
        let after = try XCTUnwrap(rich.html.range(of: "Nachher"))
        XCTAssertTrue(before.upperBound < image.lowerBound && image.upperBound < after.lowerBound)
        XCTAssertTrue(rich.html.contains("alt=\"Diagramm\""))
        XCTAssertTrue(rich.html.contains("<table>"))
        XCTAssertFalse(rich.html.contains("sendfile.php"))
        XCTAssertFalse(rich.isTruncated)
    }

    func test_layoutTable_keepsItsPictureInTheCell_andTheFigureWidth() throws {
        let html = "<figure class=\"table\"><table class=\"content\"><tbody><tr><td>"
            + "<figure class=\"image image_resized\" style=\"width:87.13%;\"><img src=\"\(self.src())\" alt=\"\" />"
            + "</figure></td><td><h2>Audio</h2></td></tr></tbody></table></figure>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        let cell = try XCTUnwrap(rich.html.range(of: "<td><figure"))
        let image = try XCTUnwrap(rich.html.range(of: self.placeholder))
        let heading = try XCTUnwrap(rich.html.range(of: "<h2>Audio"))
        XCTAssertTrue(cell.upperBound < image.lowerBound && image.upperBound < heading.lowerBound)
        XCTAssertTrue(rich.html.contains("style=\"width:87.13%;\""))
        XCTAssertEqual(rich.images.count, 1)
    }

    func test_internalImage_keepsNoOtherSource() {
        let html = "<p><img srcset=\"/sendfile.php?big=1 2x\" src=\"\(self.src())\" sizes=\"100vw\" alt=\"x\"></p>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        XCTAssertEqual(rich.images.count, 1)
        XCTAssertFalse(rich.html.contains("srcset"), rich.html)
        XCTAssertFalse(rich.html.contains("sizes"), rich.html)
        XCTAssertTrue(rich.html.contains("src=\"\(self.placeholder)\""))
        XCTAssertTrue(rich.html.contains("alt=\"x\""))
    }

    func test_theSameFile_isLoadedOnce() {
        let tag = "<img src=\"\(self.src())\" alt=\"x\">"
        let rich = CoursewareRichText.parse("<p>\(tag)</p><p>\(tag)</p>", instanceHost: self.host)
        XCTAssertEqual(rich.images.count, 1)
        XCTAssertEqual(rich.html.components(separatedBy: self.placeholder).count - 1, 2)
    }

    func test_externalImage_becomesALink_andUnsafeOnesOnlyText() {
        let rich = CoursewareRichText.parse(
            "<p><img src=\"https://cdn.example/tracker.gif\" alt=\"A &amp; B\"><img src=\"http://cdn.example/x.png\" alt=\"C\"></p>",
            instanceHost: self.host
        )
        XCTAssertEqual(rich.images, [])
        XCTAssertFalse(rich.html.contains("<img"))
        XCTAssertTrue(rich.html.contains(
            "<a class=\"studapp-external-image\" href=\"https://cdn.example/tracker.gif\">A &amp; B</a>"
        ))
        XCTAssertTrue(rich.html.contains("<span class=\"studapp-external-image\">C</span>"))
    }

    func test_externalImageWithoutAlt_isLabelledWithItsHost() {
        let rich = CoursewareRichText.parse("<img src=\"https://cdn.example/x.png\">", instanceHost: self.host)
        XCTAssertTrue(rich.html.contains(">cdn.example</a>"))
    }

    func test_imageWithoutSource_isDropped() {
        let rich = CoursewareRichText.parse("<p>a<img alt=\"leer\">b</p>", instanceHost: self.host)
        XCTAssertFalse(rich.html.contains("<img"))
        XCTAssertTrue(rich.html.contains("ab"))
    }

    func test_visibleContent_countsPicturesButNotWhitespace() {
        let rich = CoursewareRichText.parse("<p>a</p>", instanceHost: self.host)
        XCTAssertFalse(CoursewareHtmlImages.hasVisibleContent("<p> </p>"))
        XCTAssertTrue(CoursewareHtmlImages.hasVisibleContent("<p><img src=\"x\"></p>"))
        XCTAssertTrue(rich.hasVisibleContent)
    }

    func test_scriptsAndHandlers_areSanitizedBeforeRewriting() {
        let rich = CoursewareRichText.parse(
            "<p onclick=\"x()\">a<script>alert(1)</script></p>",
            instanceHost: self.host
        )
        XCTAssertFalse(rich.html.contains("script"))
        XCTAssertFalse(rich.html.contains("onclick"))
    }

    func test_lengthLimit_appliesBeforeParsing() {
        let huge = "<p>" + String(repeating: "x", count: HtmlBodySanitizer.maxInputLength + 10) + "</p>"
        let rich = CoursewareRichText.parse(huge, instanceHost: self.host)
        XCTAssertTrue(rich.isTruncated)
        XCTAssertLessThanOrEqual(rich.html.count, HtmlBodySanitizer.maxInputLength + 8)
    }

    func test_joined_keepsOrder_andEachFileOnce() {
        let first = CoursewareImage(fileId: self.fileId, alt: "a")
        let second = CoursewareImage(fileId: String(repeating: "b", count: 32), alt: "b")
        let joined = CoursewareRichText.joined([
            CoursewareRichText(html: "<p>1</p>", images: [first]),
            CoursewareRichText(html: "<p>2</p>", images: [second, first], isTruncated: true)
        ])
        XCTAssertEqual(joined.html, "<p>1</p>\n<p>2</p>")
        XCTAssertEqual(joined.images, [first, second])
        XCTAssertTrue(joined.isTruncated)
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
