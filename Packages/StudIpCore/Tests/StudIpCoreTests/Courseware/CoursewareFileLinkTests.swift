//
//  CoursewareFileLinkTests.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Links in `text` blocks to files of the instance: which ones count, how
//  they are rewritten for the app, and that all other links stay as they are.
//

@testable import StudIpCore
import XCTest

final class CoursewareFileLinkTests: StudIpTestCase {
    private let fileId = "a605e05fe4ad18233b5dff033dd1128e"
    private let host = "studip.example.org"

    func test_linksToFilesOfTheInstance_areFound() {
        let addresses = [
            "https://studip.example.org/sendfile.php?type=0&file_id=\(self.fileId)&file_name=Skript.pdf",
            "/studip/sendfile.php?type=0&file_id=\(self.fileId)",
            "sendfile.php?type=0&file_id=\(self.fileId)&file_name=Skript.pdf",
            "https://studip.example.org/jsonapi.php/v1/file-refs/\(self.fileId)",
            "https://studip.example.org/studip/jsonapi.php/v1/file-refs/\(self.fileId)/content",
            "/jsonapi.php/v1/file-refs/\(self.fileId)"
        ]
        for href in addresses {
            XCTAssertEqual(CoursewareFileLink.internalFileId(href, instanceHost: self.host), self.fileId, href)
        }
    }

    func test_otherLinks_areNotFileLinks() {
        let addresses = [
            "https://evil.example/sendfile.php?file_id=\(self.fileId)",
            "//evil.example/jsonapi.php/v1/file-refs/\(self.fileId)",
            "https://studip.example.org/jsonapi.php/v1/courses/\(self.fileId)",
            "https://studip.example.org/jsonapi.php/v1/file-refs/\(self.fileId)/terms-of-use",
            "https://studip.example.org/file-refs/\(self.fileId)",
            "https://studip.example.org/jsonapi.php/v1/file-refs/../users/me",
            "mailto:dozent@studip.example.org",
            "https://www.example.org/skript.pdf"
        ]
        for href in addresses {
            XCTAssertNil(CoursewareFileLink.internalFileId(href, instanceHost: self.host), href)
        }
    }

    /// A recorded editor link: the address becomes the app's own, the icon
    /// placeholder names the file's extension, the text stays.
    func test_fileLink_isRewritten_withIconInFront() {
        let href = "https://studip.example.org/sendfile.php?type=0&amp;file_id=\(self.fileId)"
            + "&amp;file_name=Skript%20Woche%201.PDF"
        let html = "<p>Siehe <a href=\"\(href)\" target=\"_blank\" rel=\"noopener\">Skript</a> und "
            + "<a href=\"https://www.example.org/\">Web</a>.</p>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        guard case let .html(text) = rich.segments.first, rich.segments.count == 1 else {
            return XCTFail("one html piece expected: \(rich.segments)")
        }
        XCTAssertTrue(text.contains(
            "<a class=\"studapp-file-link\" href=\"studapp-file-link:\(self.fileId)\">"
                + "<img class=\"studapp-file-icon\" src=\"studapp-file-icon:pdf\" alt=\"\" aria-hidden=\"true\">"
                + "Skript</a>"
        ), text)
        XCTAssertFalse(text.contains("sendfile.php"))
        XCTAssertTrue(text.contains("href=\"https://www.example.org/\""))
    }

    func test_fileRefLink_withoutName_getsTheGenericIcon() {
        let html = "<a href=\"/jsonapi.php/v1/file-refs/\(self.fileId)\">Material</a>"
        let rich = CoursewareRichText.parse(html, instanceHost: self.host)
        guard case let .html(text) = rich.segments.first else { return XCTFail("html expected") }
        XCTAssertTrue(text.contains("src=\"studapp-file-icon:\""), text)
    }

    func test_appAddress_givesBackTheFileId_only() throws {
        XCTAssertEqual(
            try CoursewareFileLink.fileId(of: XCTUnwrap(URL(string: "studapp-file-link:\(self.fileId)"))),
            self.fileId
        )
        for address in ["studapp-file-link:../x", "https://studip.example.org/", "studapp-file:\(self.fileId)"] {
            XCTAssertNil(try CoursewareFileLink.fileId(of: XCTUnwrap(URL(string: address))), address)
        }
    }

    func test_fileExtension_isPlainOrEmpty() {
        XCTAssertEqual(CoursewareFileLink.fileExtension(of: "sendfile.php?file_name=a.Docx"), "docx")
        XCTAssertEqual(CoursewareFileLink.fileExtension(of: "sendfile.php?file_name=a"), "")
        XCTAssertEqual(CoursewareFileLink.fileExtension(of: "sendfile.php?file_name=a.p%22df"), "")
        XCTAssertEqual(CoursewareFileLink.fileExtension(of: "sendfile.php"), "")
    }
}
