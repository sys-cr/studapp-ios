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
            .headline(CoursewareHeadline(
                title: "Was ist ein Algorithmus?",
                subtitle: "Begriffe und Beispiele",
                secondSubtitle: "ca. 20 Minuten",
                style: .bigIconBefore,
                height: .half,
                background: .color("#28497c"),
                textColor: "#ffffff",
                textBackgroundColor: "#000000",
                icon: "learnmodule"
            ))
        )
        XCTAssertEqual(blocks["5"], .keyPoint(CoursewareKeyPoint(
            text: "Merke: Jeder Algorithmus muss terminieren.",
            icon: "exclaim-circle",
            color: "#d60000"
        )))
        XCTAssertEqual(
            blocks["6"],
            .code(content: "def ggt(a, b):\n    while b:\n        a, b = b, a % b\n    return a", language: "python")
        )
        XCTAssertEqual(blocks["11"], .typewriter(CoursewareTypewriter(
            text: "Programmieren ist Problemlösen.",
            font: .typewriter,
            scale: 1,
            characterDelay: 100
        )))
        guard case let .text(rich) = blocks["4"] else { return XCTFail("text expected") }
        XCTAssertTrue(rich.images.contains(CoursewareImage(
            fileId: "c86a2f0fcf5e9418296413f3d37aa5e5",
            alt: "Ablaufdiagramm eines Algorithmus"
        )))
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
        guard case let .gallery(gallery) = blocks["20"] else { return XCTFail("gallery expected") }
        XCTAssertEqual(gallery.layout, .grid)
        XCTAssertEqual(gallery.pictures.map(\.id), ["c86a2f0fcf5e9418296413f3d37aa5e5"])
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
        guard case let .timeline(timeline) = blocks["28"] else { return XCTFail("timeline expected") }
        XCTAssertEqual(timeline.items.map(\.title), ["Turingmaschine", "Von-Neumann-Architektur"])
        XCTAssertEqual(timeline.dateFormat, .date)
        XCTAssertEqual(timeline.items.first?.color, "#28497c", "legacy name `blue`")
        XCTAssertEqual(timeline.items.first?.icon, "info")
        XCTAssertEqual(blocks["29"], .confirm(text: "Ich habe das Kapitel gelesen."))
        XCTAssertEqual(blocks["30"], .chart(CoursewareChart(title: "Ergebnis", kind: .bar, entries: [
            CoursewareChart.Entry(label: "A", value: 3, color: "#3498db"),
            CoursewareChart.Entry(label: "B", value: 5, color: "#c0392b")
        ])))
        XCTAssertEqual(
            blocks["31"],
            .dialogCards([CoursewareDialogCard(id: 0, frontText: "Frage", backText: "Antwort")])
        )
        XCTAssertEqual(
            blocks["32"],
            .imageMap(CoursewareImageMap(image: "c86a2f0fcf5e9418296413f3d37aa5e5", areas: []))
        )
        guard case .comparison = blocks["33"]
        else { return XCTFail("comparison expected: \(String(describing: blocks["33"]))") }
        XCTAssertEqual(blocks["34"], .canvas(CoursewareCanvas(title: "Zeichenfläche", image: nil)))
        XCTAssertEqual(blocks["35"], .fallback(CoursewareFallback(reason: .unsupportedType, blockType: "lti")))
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
        guard case let .timeline(timeline) = content else { return XCTFail("timeline expected") }
        XCTAssertEqual(timeline.items.map(\.title), ["B", "A"])
    }

    /// The app shows a list whole or leaves it to the web, never cut short.
    func test_listBlocks_beyondTheLimit_openTheWeb() throws {
        func timeline(_ count: Int) throws -> CoursewareBlockContent {
            try CoursewareFixtures.content(
                type: "timeline",
                payload: ["items": Array(repeating: ["date": "1936-01-01", "title": "A"], count: count)]
            )
        }
        guard case let .timeline(full) = try timeline(CoursewareLimits.maxListEntries)
        else { return XCTFail("timeline expected") }
        XCTAssertEqual(full.items.count, CoursewareLimits.maxListEntries)
        XCTAssertEqual(
            try timeline(CoursewareLimits.maxListEntries + 1),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "timeline"))
        )
    }

    func test_headline_backgrounds() throws {
        let fileId = String(repeating: "a", count: 32)
        func background(_ payload: [String: Any]) throws -> CoursewareHeadline.Background? {
            guard case let .headline(headline) = try CoursewareFixtures.content(type: "headline", payload: payload)
            else { return nil }
            return headline.background
        }
        XCTAssertEqual(
            try background(["background_type": "image", "background_image_id": fileId, "background_color": "#ABC"]),
            .image(fileId: fileId, fallback: "#aabbcc")
        )
        XCTAssertEqual(
            try background([
                "background_type": "image",
                "background_image_id": fileId,
                "background_image_type": "stock-images"
            ]),
            .color("#28497c"),
            "stock images are no file refs"
        )
        XCTAssertEqual(try background(["background_type": "image", "background_image_id": "../x"]), .color("#28497c"))
        XCTAssertEqual(try background(["background_type": "gradient", "gradient": ""]), .gradient("color-blue"))
        XCTAssertEqual(try background(["background_type": "gradient", "gradient": "paper"]), .gradient("paper"))
        XCTAssertEqual(try background(["background_color": "url(x)"]), .color("#28497c"))
    }

    func test_headline_unknownValues_fallBackToTheDefaults() throws {
        let content = try CoursewareFixtures.content(type: "headline", payload: [
            "title": "T",
            "style": "spiral",
            "height": "huge",
            "text_color": "red; background:url(x)",
            "icon": "../../etc/passwd"
        ])
        XCTAssertEqual(content, .headline(CoursewareHeadline(title: "T")))
    }

    func test_keyPoint_colours_paletteLegacyAndUnknown() throws {
        func color(_ value: Any?) throws -> String? {
            var payload: [String: Any] = ["text": "x"]
            payload["color"] = value
            guard case let .keyPoint(point) = try CoursewareFixtures.content(type: "key-point", payload: payload)
            else { return nil }
            return point.color
        }
        XCTAssertEqual(try color("studip-green"), "#008512")
        XCTAssertEqual(try color("grey"), "#636a71")
        XCTAssertEqual(try color("pumpkin"), "#f26e00")
        XCTAssertEqual(try color("nonsense"), "#000000", "the web shows unknown colours black")
        XCTAssertEqual(try color(nil), "#000000")
    }

    func test_typewriter_speedsAndSizes() throws {
        func typewriter(_ payload: [String: Any]) throws -> CoursewareTypewriter? {
            guard case let .typewriter(value) = try CoursewareFixtures.content(type: "typewriter", payload: payload)
            else { return nil }
            return value
        }
        XCTAssertEqual(try typewriter(["speed": "0", "size": "size-huge"])?.characterDelay, 200)
        XCTAssertEqual(try typewriter(["speed": 3, "size": "size-huge"])?.scale, 2)
        XCTAssertEqual(try typewriter(["speed": "9"])?.characterDelay, 25)
        XCTAssertEqual(try typewriter(["speed": 1e300])?.characterDelay, 25, "beyond Int")
        XCTAssertEqual(try typewriter(["speed": "-1e300"])?.characterDelay, 200)
        XCTAssertEqual(try typewriter(["font": "font-georgia"])?.font, .georgia)
        XCTAssertEqual(try typewriter(["font": "comic-sans"])?.font, .standard)
    }

    // MARK: - Pictures and data

    func test_chart_kindsColoursAndBadValues() throws {
        let content = try CoursewareFixtures.content(type: "chart", payload: [
            "label": "Wahl",
            "type": "doughnut",
            "content": [
                ["label": "SPD", "value": "25.7", "color": "red"],
                ["label": "CDU", "value": -8.8, "color": "black"],
                ["label": "x", "value": "viel", "color": "red"],
                ["label": "y", "value": "1", "color": "pink"]
            ]
        ])
        XCTAssertEqual(content, .chart(CoursewareChart(title: "Wahl", kind: .doughnut, entries: [
            CoursewareChart.Entry(label: "SPD", value: 25.7, color: "#c0392b"),
            CoursewareChart.Entry(label: "CDU", value: -8.8, color: "#000000"),
            CoursewareChart.Entry(label: "y", value: 1, color: "#3498db")
        ])))
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "chart", payload: ["content": []]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "chart"))
        )
    }

    func test_gallery_keepsOnlyPicturesWithValidIds() throws {
        let id = String(repeating: "b", count: 32)
        let content = try CoursewareFixtures.content(type: "gallery", payload: [
            "layout": "grid",
            "show_filenames": "true",
            "files": [
                ["id": id, "attributes": ["name": "mond.jpg", "mime-type": "image/jpeg", "description": "Vollmond"]],
                ["id": "../x", "attributes": ["name": "x.jpg", "mime-type": "image/jpeg"]],
                [
                    "id": String(repeating: "c", count: 32),
                    "attributes": ["name": "a.pdf", "mime-type": "application/pdf"]
                ]
            ]
        ])
        XCTAssertEqual(content, .gallery(CoursewareGallery(
            layout: .grid,
            pictures: [CoursewareGallery.Picture(id: id, name: "mond.jpg", description: "Vollmond")],
            showsNames: true
        )))
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "gallery", payload: ["folder_id": "x"]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "gallery")),
            "a hidden folder lists no files"
        )
    }

    func test_beforeAfter_onlyFileStorePicturesCompare() throws {
        let id = String(repeating: "d", count: 32)
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "before-after", payload: [
                "before_source": "studip", "before_file_id": id, "after_source": "studip", "after_file_id": id
            ]),
            .comparison(CoursewareComparison(before: id, after: id))
        )
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "before-after", payload: [
                "before_source": "web", "before_web_url": "https://x.example/a.jpg",
                "after_source": "web", "after_web_url": "https://x.example/b.jpg"
            ]),
            .fallback(CoursewareFallback(reason: .needsWeb, blockType: "before-after"))
        )
    }

    func test_imageMap_areasTargetsAndColours() throws {
        let content = try CoursewareFixtures.content(type: "image-map", payload: [
            "file_id": String(repeating: "e", count: 32),
            "shapes": [
                [
                    "type": "rect",
                    "data": [
                        "X": "526",
                        "Y": 953,
                        "width": "100",
                        "height": "30",
                        "color": "white",
                        "text": "Antarktis",
                        "textcolor": "purple"
                    ],
                    "title": "Antarktis", "link_type": "external",
                    "target_external": "https://de.wikipedia.org/wiki/Antarktis"
                ],
                [
                    "type": "arc", "data": ["centerX": 10, "centerY": 20, "radius": 5, "color": "black", "text": "A"],
                    "title": "Seite", "link_type": "internal", "target_internal": "12"
                ],
                [
                    "type": "ellipse", "data": [
                        "X": 1,
                        "Y": 2,
                        "radiusX": 3,
                        "radiusY": 4,
                        "color": "transparent",
                        "text": "unsichtbar"
                    ],
                    "title": "Unsicher", "link_type": "external", "target_external": "javascript:alert(1)"
                ],
                ["type": "rect", "data": ["X": "x"], "title": "kaputt"],
                ["type": "polygon", "data": [:], "title": "unbekannt"]
            ]
        ])
        guard case let .imageMap(map) = content else { return XCTFail("image map expected") }
        XCTAssertEqual(map.areas, try [
            CoursewareImageMap.Area(
                outline: .rect(x: 526, y: 953, width: 100, height: 30), fill: "#ffffff", text: "Antarktis",
                textColor: "#9b59b6", title: "Antarktis",
                target: .external(XCTUnwrap(URL(string: "https://de.wikipedia.org/wiki/Antarktis")))
            ),
            CoursewareImageMap.Area(
                outline: .circle(centerX: 10, centerY: 20, radius: 5), fill: "#000000", text: "A",
                textColor: "#ffffff", title: "Seite", target: .page("12")
            ),
            CoursewareImageMap.Area(
                outline: .ellipse(centerX: 1, centerY: 2, radiusX: 3, radiusY: 4), fill: nil, text: "",
                textColor: "#000000", title: "Unsicher", target: .none
            )
        ])
    }

    func test_dialogCards_andCanvas() throws {
        let id = String(repeating: "f", count: 32)
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "dialog-cards", payload: ["cards": [
                ["front_text": "Welche Mondphase?", "front_file_id": id, "back_text": "Halbmond", "back_file_id": "x"],
                ["front_text": "", "back_text": ""]
            ]]),
            .dialogCards([CoursewareDialogCard(
                id: 0,
                frontText: "Welche Mondphase?",
                frontImage: id,
                backText: "Halbmond"
            )])
        )
        XCTAssertEqual(
            try CoursewareFixtures.content(
                type: "canvas",
                payload: ["title": "Sterne", "image": "true", "file_id": id]
            ),
            .canvas(CoursewareCanvas(title: "Sterne", image: id))
        )
        XCTAssertEqual(
            try CoursewareFixtures.content(type: "canvas", payload: ["image": "false", "file_id": id]),
            .canvas(CoursewareCanvas(title: "", image: nil))
        )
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
        case let .text(rich):
            XCTAssertTrue(rich.images.allSatisfy { CoursewareIds.isValidFileId($0.fileId) })
            XCTAssertFalse(rich.html.contains("<script"))
        default: break
        }
    }
}
