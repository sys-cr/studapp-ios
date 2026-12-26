//
//  CoursewareFileLinkIconsTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Icons of file links in Courseware text: the placeholder becomes the
//  files area's icon as a `data:` picture, and a tap on such a link
//  becomes a request for the opener.
//

@testable import StudApp
import StudIpCore
import SwiftUI
import UIKit
import XCTest

@MainActor
final class CoursewareFileLinkIconsTests: XCTestCase {
    private let fileId = "a605e05fe4ad18233b5dff033dd1128e"

    func test_placeholder_becomesTheIconPicture() throws {
        let rich = CoursewareRichText.parse(
            "<p><a href=\"sendfile.php?type=0&amp;file_id=\(self.fileId)&amp;file_name=Skript.pdf\">Skript</a></p>",
            instanceHost: "studip.example.org"
        )
        let filled = CoursewareFileLinkIcons.filled(rich.html, colorScheme: .light, scale: 2)
        XCTAssertFalse(filled.contains("studapp-file-icon:"))
        let prefix = "src=\"data:image/png;base64,"
        let start = try XCTUnwrap(filled.range(of: prefix))
        let end = try XCTUnwrap(filled[start.upperBound...].firstIndex(of: "\""))
        let data = try XCTUnwrap(Data(base64Encoded: String(filled[start.upperBound ..< end])))
        let image = try XCTUnwrap(UIImage(data: data))
        // The list-row tile of the files area: 32 pt.
        XCTAssertEqual(image.size.width * image.scale, 64, accuracy: 1)
        XCTAssertTrue(filled.contains(">Skript</a>"))
    }

    func test_htmlWithoutFileLinks_staysAsItIs() {
        let html = "<p><a href=\"https://www.example.org/\">Web</a></p>"
        XCTAssertEqual(CoursewareFileLinkIcons.filled(html, colorScheme: .dark, scale: 3), html)
    }

    func test_tap_onFileLink_asksTheOpener_andOthersAreLeftAlone() throws {
        let request = try XCTUnwrap(
            CoursewareFileLinkIcons.request(for: XCTUnwrap(URL(string: "studapp-file-link:\(self.fileId)")))
        )
        XCTAssertEqual(request.fileId, self.fileId)
        XCTAssertNil(request.kind)
        XCTAssertNil(try CoursewareFileLinkIcons.request(for: XCTUnwrap(URL(string: "https://www.example.org/"))))
    }

    /// Without a description a picture is read out by its file name.
    func test_loadedPicture_isNamedWhenItHasNoDescription() {
        let html = "<p>1 > 0<img src=\"sendfile.php?type=0&amp;file_id=\(self.fileId)\"></p>"
        let rich = CoursewareRichText.parse(html, instanceHost: "studip.example.org")
        let picture = CoursewareImageData.Picture(address: "data:image/png;base64,AA", fileName: "Plan \"A\".png")

        let filled = CoursewareImageData.filled(rich.html, images: rich.images, pictures: [self.fileId: picture])

        XCTAssertTrue(filled.contains("alt=\"Plan &quot;A&quot;.png\""), filled)
        XCTAssertTrue(filled.contains("src=\"data:image/png;base64,AA\""), filled)
    }

    func test_loadedPicture_keepsItsDescription() {
        let image = CoursewareImage(fileId: self.fileId, alt: "Lageplan")
        let html = "<img alt=\"Lageplan\" src=\"\(image.placeholderSource)\"><img alt=\"\" src=\"x\">"
        let picture = CoursewareImageData.Picture(address: "data:,", fileName: "a.png")
        XCTAssertEqual(
            CoursewareImageData.filled(html, images: [image], pictures: [self.fileId: picture]),
            "<img alt=\"Lageplan\" src=\"data:,\"><img alt=\"\" src=\"x\">"
        )
    }

    func test_extension_mapsToTheFilesAreaType() {
        XCTAssertEqual(CoursewareFileLinkIcons.mimeType(forExtension: "pdf"), "application/pdf")
        XCTAssertEqual(CoursewareFileLinkIcons.mimeType(forExtension: ""), "application/octet-stream")
        XCTAssertEqual(CoursewareFileLinkIcons.mimeType(forExtension: "zzzunknown"), "application/octet-stream")
    }
}
