//
//  CoursewareBlockDecoderTests.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Every core block type as recorded from Stud.IP 6.2, plus payload
//  variants (booleans as strings, missing fields, swapped types) and the
//  fallbacks the block table prescribes.
//

@testable import StudIpCore
import XCTest

final class CoursewareBlockDecoderTests: StudIpTestCase {
    private func recorded(_ page: String) throws -> [String: CoursewareBlockContent] {
        let blocks = try CoursewareFixtures.blocks(CoursewareFixtures.page(page))
        return Dictionary(blocks.map { ($0.id, $0.content) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Recorded page 2

    func test_recorded_textHeadlineKeyPointCodeTypewriter() throws {
        let blocks = try self.recorded("element-2")
        XCTAssertEqual(
            blocks["3"],
            .headline(
                title: "Was ist ein Algorithmus?",
                subtitle: "Begriffe und Beispiele",
                secondSubtitle: "ca. 20 Minuten"
            )
        )
        XCTAssertEqual(blocks["5"], .keyPoint(text: "Merke: Jeder Algorithmus muss terminieren."))
        XCTAssertEqual(
            blocks["6"],
            .code(content: "def ggt(a, b):\n    while b:\n        a, b = b, a % b\n    return a", language: "python")
        )
        XCTAssertEqual(blocks["11"], .typewriter(text: "Programmieren ist Problemlösen."))
        guard case let .text(rich) = blocks["4"] else { return XCTFail("text expected") }
        XCTAssertTrue(rich.segments.contains(.image(CoursewareImage(
            fileId: "c86a2f0fcf5e9418296413f3d37aa5e5",
            alt: "Ablaufdiagramm eines Algorithmus"
        ))))
    }

    func test_recorded_links_httpsOpens_httpIsTextOnly() throws {
        let blocks = try self.recorded("element-2")
        guard case let .link(safe) = blocks["7"], case let .link(plain) = blocks["8"] else {
            return XCTFail("links expected")
        }
        XCTAssertEqual(safe.url?.absoluteString, "https://de.wikipedia.org/wiki/Algorithmus")
        XCTAssertEqual(safe.displayText, "de.wikipedia.org")
        XCTAssertEqual(safe.title, "Algorithmus in der Wikipedia")
        XCTAssertNil(plain.url)
        XCTAssertEqual(plain.displayText, "http://example.org/unsicher")
    }

    func test_recorded_dates_timestampInMilliseconds() throws {
        let blocks = try self.recorded("element-2")
        XCTAssertEqual(blocks["9"], .date(Date(timeIntervalSince1970: 1_793_523_600), style: .countdown))
        XCTAssertEqual(blocks["10"], .date(Date(timeIntervalSince1970: 1_797_598_800), style: .date))
    }

    // MARK: - Recorded page 3

    func test_recorded_documentDownloadAndDownloadableFalse() throws {
        let blocks = try self.recorded("element-3")
        XCTAssertEqual(
            blocks["12"],
            .file(CoursewareFileBlock(title: "Vorlesungsskript", fileId: "99690e62ae1330ff96cf7b220b07939f"))
        )
        XCTAssertEqual(blocks["13"], .fallback(CoursewareFallback(reason: .needsWeb, blockType: "document")))
        XCTAssertEqual(
            blocks["14"],
            .file(CoursewareFileBlock(
                title: "Übungsblatt 1",
                info: "Abgabe bis Freitag",
                fileId: "99690e62ae1330ff96cf7b220b07939f"
            ))
        )
    }

    func test_recorded_media_studipFilePlays_webIsLink() throws {
        let blocks = try self.recorded("element-3")
        XCTAssertEqual(
            blocks["15"],
            .media(CoursewareMediaBlock(kind: .audio, title: "Begrüßung", fileId: "6d1fc1e985c4e620c3846c1a38a2d483"))
        )
        XCTAssertEqual(
            blocks["17"],
            .media(CoursewareMediaBlock(kind: .video, title: "Demo-Video", fileId: "67610766c8dee3c816621bcfbc32ed36"))
        )
        guard case let .link(audioWeb) = blocks["16"], case let .link(videoWeb) = blocks["18"] else {
            return XCTFail("web media is a link")
        }
        XCTAssertEqual(audioWeb.url?.host, "example.org")
        XCTAssertEqual(videoWeb.url?.lastPathComponent, "video.mp4")
    }

    func test_recorded_folderFilesGalleryEmbedIframe() throws {
        let blocks = try self.recorded("element-3")
        guard case let .folder(title, files) = blocks["19"] else { return XCTFail("folder expected") }
        XCTAssertEqual(title, "Material zum Kurs")
        XCTAssertEqual(files.count, 5)
        XCTAssertEqual(
            files.first,
            CoursewareFolderFile(
                id: "6d1fc1e985c4e620c3846c1a38a2d483",
                name: "ansage.m4a",
                mimeType: "audio/mp4",
                filesize: 18_551
            )
        )
        XCTAssertEqual(blocks["20"], .fallback(CoursewareFallback(reason: .unsupportedType, blockType: "gallery")))
        guard case let .link(embed) = blocks["21"] else { return XCTFail("embed is a link") }
        XCTAssertEqual(embed.provider, "youtube")
        XCTAssertEqual(embed.title, "Einführungsvideo")
        guard case let .link(frame) = blocks["22"] else { return XCTFail("plain iframe is a link") }
        XCTAssertEqual(frame.url?.host, "www.openstreetmap.org")
        XCTAssertEqual(blocks["23"], .fallback(CoursewareFallback(reason: .needsWeb, blockType: "iframe")))
    }

    // MARK: - Recorded page 4

    func test_recorded_timelineConfirmAndFallbacks() throws {
        let blocks = try self.recorded("element-4")
        guard case let .timeline(items) = blocks["28"] else { return XCTFail("timeline expected") }
        XCTAssertEqual(items.map(\.title), ["Turingmaschine", "Von-Neumann-Architektur"])
        XCTAssertEqual(blocks["29"], .confirm(text: "Ich habe das Kapitel gelesen."))
        for (id, type) in [
            ("30", "chart"),
            ("31", "dialog-cards"),
            ("32", "image-map"),
            ("33", "before-after"),
            ("34", "canvas"),
            ("35", "lti")
        ] {
            XCTAssertEqual(blocks[id], .fallback(CoursewareFallback(reason: .unsupportedType, blockType: type)), type)
        }
        XCTAssertEqual(
            blocks["36"],
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "blubber")),
            "empty thread id"
        )
    }

    // MARK: - Payload variants

    func test_timeline_sortDescending() throws {
        let content = try CoursewareFixtures.content(type: "timeline", payload: [
            "sort": "desc",
            "items": [["date": "1936-01-01", "title": "A"], ["date": "1945-01-01", "title": "B"]]
        ])
        guard case let .timeline(items) = content else { return XCTFail("timeline expected") }
        XCTAssertEqual(items.map(\.title), ["B", "A"])
    }

    func test_booleansAsStringsAndValues() throws {
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "iframe", payload: [
                "url": "https://a.example",
                "submit_user_id": true
            ]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "iframe"))
        )
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "document", payload: [
                "file_id": String(repeating: "a", count: 32),
                "downloadable": false
            ]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "document"))
        )
        guard case .file = try CoursewareFixtures.content(
            type: "document",
            payload: ["file_id": String(repeating: "a", count: 32)]
        ) else {
            return XCTFail("downloadable is the default")
        }
    }

    func test_confirm_isShownNatively_withItsStatementTrimmed() throws {
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "confirm", payload: ["text": "  Ich habe das Kapitel gelesen.\n"]),
            .confirm(text: "Ich habe das Kapitel gelesen.")
        )
        XCTAssertEqual(try CoursewareFixtures.content(type: "confirm", payload: [:]), .confirm(text: ""))
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "confirm", payload: ["text": "<b>Gelesen</b>"]),
            .confirm(text: "Gelesen"),
            "plain text only, as for every block but text"
        )
    }

    func test_dateTimestampInSeconds_andMissing() throws {
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "date", payload: ["timestamp": "1793523600", "style": "date"]),
            .date(Date(timeIntervalSince1970: 1_793_523_600), style: .date)
        )
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "date", payload: [:]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "date"))
        )
    }

    func test_audioFolderAndHomeworkFolder_goToTheWeb() throws {
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "audio", payload: ["source": "studip_folder", "folder_id": "x"]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "audio"))
        )
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "folder", payload: ["folder-type": "HomeworkFolder", "files": []]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "folder"))
        )
    }

    func test_internalLink_validTarget_orFallback() throws {
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "link", payload: ["type": "internal", "target": "9", "title": "AVL"]),
            .internalLink(title: "AVL", targetId: "9")
        )
        for target in ["../9", "9/../1", "%2F9", "٩", "", "1234567890123456789"] {
            XCTAssertEqual(
                try CoursewareFixtures.content(type: "link", payload: ["type": "internal", "target": target]),
                .fallback(CoursewareFallback(reason: .needsWeb, blockType: "link")),
                target
            )
        }
    }

    func test_unknownAndErrorTypes_areFallbacks() throws {
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "error", payload: [:]),
            .fallback(CoursewareFallback(reason: .unsupportedType, blockType: "error"))
        )
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "plugin-quiz", payload: ["x": 1]),
            .fallback(CoursewareFallback(reason: .unsupportedType, blockType: "plugin-quiz"))
        )
    }

    func test_linkSchemes_neverOpen() throws {
        for address in [
            "javascript:alert(1)",
            "intent://x#Intent;end",
            "de.studapp2.open://x",
            "https://user:pw@host.example/",
            "data:text/html,x",
            "http://plain.example"
        ] {
            let content = try CoursewareFixtures.content(type: "link", payload: ["type": "external", "url": address])
            guard case let .link(link) = content else { return XCTFail("link expected") }
            XCTAssertNil(link.url, address)
        }
    }

    // MARK: - Fuzzing

    /// Swapped types, missing fields and huge strings never crash and never
    /// yield a request target that breaks the id rules.
    func test_fuzzedPayloads_decodeWithoutCrash() throws {
        let types = [
            "text",
            "headline",
            "link",
            "document",
            "download",
            "audio",
            "video",
            "key-point",
            "code",
            "date",
            "typewriter",
            "table-of-contents",
            "timeline",
            "folder",
            "confirm",
            "blubber",
            "embed",
            "iframe",
            "x"
        ]
        let values: [Any] = [
            NSNull(),
            1,
            -1.5,
            true,
            "",
            "true",
            [1, 2],
            ["a": "b"],
            String(repeating: "<p>x", count: 70_000),
            "../users/me",
            "%2F",
            String(repeating: "f", count: 32)
        ]
        var generator = SystemRandomNumberGenerator()
        for type in types {
            for _ in 0 ..< 40 {
                var payload: [String: Any] = [:]
                for key in [
                    "text",
                    "title",
                    "url",
                    "file_id",
                    "target",
                    "type",
                    "source",
                    "files",
                    "items",
                    "timestamp",
                    "downloadable",
                    "submit_user_id",
                    "content",
                    "thread_id",
                    "web_url",
                    "sort"
                ] {
                    if Bool.random(using: &generator) { payload[key] = values.randomElement(using: &generator) }
                }
                let content = try CoursewareFixtures.content(type: type, payload: payload)
                self.assertSafeTargets(content)
            }
        }
    }

    private func assertSafeTargets(_ content: CoursewareBlockContent) {
        switch content {
        case let .file(file): XCTAssertTrue(CoursewareIds.isValidFileId(file.fileId))
        case let .media(media): XCTAssertTrue(CoursewareIds.isValidFileId(media.fileId))
        case let .internalLink(_, target): XCTAssertTrue(CoursewareIds.isValidNumeric(target))
        case let .folder(_, files): XCTAssertTrue(files.allSatisfy { CoursewareIds.isValidFileId($0.id) })
        case let .link(link): if let url = link.url { XCTAssertTrue(ExternalLinkSanitizer.isSafe(url)) }
        case let .blubber(thread): XCTAssertTrue(CoursewareIds.isValidFileId(thread))
        case let .text(rich): XCTAssertLessThanOrEqual(rich.segments.count, 10_000)
        default: break
        }
    }
}
