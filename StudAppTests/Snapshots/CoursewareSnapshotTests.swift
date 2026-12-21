//
//  CoursewareSnapshotTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Reference renders of the Courseware reader: unit list, table
//  of contents (deep, locked), a page with every native block type and the
//  fallback rows, empty, loading, error and "outdated"; each light/dark at
//  default and largest type size, plus one high-contrast render.
//

import SnapshotTesting
@testable import StudApp
import StudIpCore
import StudIpUI
import SwiftUI
import XCTest

@MainActor
final class CoursewareSnapshotTests: XCTestCase {
    func testUnitList() {
        assertSnapshotMatrix("courseware_units") {
            CoursewareUnitListView(
                state: .loaded(CoursewareScenes.units, isStale: false),
                onSelect: { _ in },
                onRetry: {}
            )
        }
    }

    func testUnitListStaleAndEmpty() {
        assertSnapshotMatrix("courseware_units_stale_empty") {
            CoursewareUnitListView(state: .loaded([], isStale: true), onSelect: { _ in }, onRetry: {})
        }
    }

    func testContents() {
        assertSnapshotMatrix("courseware_contents") {
            CoursewareContentsSheet(model: CoursewareScenes.reader(currentId: "9", page: .loading)) { _ in }
        }
    }

    func testPageWithNativeBlocks() {
        assertSnapshotMatrix("courseware_page_blocks") {
            CoursewareReaderView(model: CoursewareScenes.reader(
                currentId: "2",
                page: .loaded(CoursewareScenes.blocksPage, isStale: false)
            ))
        }
    }

    func testPageWithSectionsAndFallbacks() {
        assertSnapshotMatrix("courseware_page_fallbacks") {
            CoursewareReaderView(model: CoursewareScenes.reader(
                currentId: "4",
                page: .loaded(CoursewareScenes.fallbackPage, isStale: true)
            ))
        }
    }

    func testStates() {
        assertSnapshotMatrix("courseware_page_locked") {
            CoursewareReaderView(model: CoursewareScenes.reader(currentId: "11", page: .locked))
        }
        assertSnapshotMatrix("courseware_page_empty") {
            CoursewareReaderView(model: CoursewareScenes.reader(currentId: "10", page: .loaded(
                CoursewarePage(id: "10", title: "Rotationen", containers: []), isStale: false
            )))
        }
        assertSnapshotMatrix("courseware_page_loading") {
            CoursewareReaderView(model: CoursewareScenes.reader(currentId: "3", page: .loading))
        }
        assertSnapshotMatrix("courseware_page_error") {
            CoursewareReaderView(model: CoursewareScenes.reader(currentId: "3", page: .failed(.transient)))
        }
    }

    func testHighContrast() {
        NSTimeZone.default = TimeZone(identifier: "UTC") ?? .gmt
        StudAppActiveColorScheme.apply(.aurora, increasedContrast: true)
        defer { StudAppActiveColorScheme.apply(.aurora, increasedContrast: false) }
        let traits = UITraitCollection(traitsFrom: [
            UITraitCollection(userInterfaceStyle: .light),
            UITraitCollection(accessibilityContrast: .high)
        ])
        let view = CoursewareReaderView(
            model: CoursewareScenes.reader(currentId: "2", page: .loaded(CoursewareScenes.blocksPage, isStale: true))
        )
        .environment(\.studAppPinnedNow, SnapshotFixtures.pinnedNow)
        assertSnapshot(
            of: view,
            as: .image(layout: .device(config: .iPhone13Pro), traits: traits),
            named: "courseware_high_contrast"
        )
    }
}

/// Sample content, close to the recorded test unit.
@MainActor
enum CoursewareScenes {
    static let context = CoursewareContext(
        orgId: SnapshotFixtures.orgId,
        courseId: "a07535cf2f8a72df33c12ddfa4b53dde",
        jsonApiBaseUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
        webRoot: URL(string: "https://studip.example.org/"),
        offersBlubber: false
    )

    static let units = [
        CoursewareUnit(
            id: "1", position: 0, rootElementId: "1", title: "Grundlagen der Informatik",
            description: "Einführung in Algorithmen, Datenstrukturen und Rechnerarchitektur."
        ),
        CoursewareUnit(
            id: "2", position: 1, rootElementId: "12", title: "Statistik kompakt",
            description: "Lagemaße, Streuung und Korrelation.", isSequential: true
        ),
        CoursewareUnit(id: "3", position: 2, rootElementId: "20", title: "Projektarbeit", rootCanVisit: false)
    ]

    static let tree = CoursewareTree(
        root: CoursewareNode(id: "1", parentId: nil, title: "Grundlagen der Informatik", position: 0),
        descendants: [
            CoursewareNode(id: "2", parentId: "1", title: "Kapitel 1: Einführung", position: 0),
            CoursewareNode(id: "3", parentId: "2", title: "Medien und Dateien", position: 0),
            CoursewareNode(id: "4", parentId: "2", title: "Abschnitte und weitere Blöcke", position: 1),
            CoursewareNode(id: "5", parentId: "1", title: "Kapitel 2: Vertiefung", position: 1),
            CoursewareNode(id: "7", parentId: "5", title: "Datenstrukturen", position: 0),
            CoursewareNode(id: "8", parentId: "7", title: "Bäume", position: 0),
            CoursewareNode(id: "9", parentId: "8", title: "AVL-Bäume", position: 0),
            CoursewareNode(id: "10", parentId: "9", title: "Rotationen", position: 0),
            CoursewareNode(id: "11", parentId: "5", title: "Hausaufgabe", position: 1, purpose: .task, canVisit: false)
        ]
    )

    static func reader(currentId: String, page: CoursewarePageState) -> CoursewareReaderModel {
        CoursewareReaderModel(
            context: self.context,
            unit: self.units[0],
            tree: self.tree,
            currentId: currentId,
            page: page
        )
    }

    private static func block(
        _ id: Int,
        _ type: String,
        _ title: String,
        _ content: CoursewareBlockContent
    ) -> CoursewareBlock {
        CoursewareBlock(id: String(id), type: type, title: title, content: content)
    }

    private static let fileId = "99690e62ae1330ff96cf7b220b07939f"

    static let blocksPage = CoursewarePage(id: "2", title: "Kapitel 1: Einführung", containers: [
        CoursewareContainer(id: "1", kind: .list, sections: [CoursewareSection(name: "", blocks: [
            block(
                1,
                "headline",
                "Blickfang",
                .headline(
                    title: "Was ist ein Algorithmus?",
                    subtitle: "Begriffe und Beispiele",
                    secondSubtitle: "ca. 20 Minuten"
                )
            ),
            block(2, "key-point", "Merksatz", .keyPoint(text: "Merke: Jeder Algorithmus muss terminieren.")),
            block(
                3,
                "code",
                "Quelltext",
                .code(
                    content: "def ggt(a, b):\n    while b:\n        a, b = b, a % b\n    return a",
                    language: "python"
                )
            ),
            block(
                4,
                "link",
                "Link",
                .link(CoursewareExternalLink(
                    title: "Algorithmus in der Wikipedia",
                    url: URL(string: "https://de.wikipedia.org/wiki/Algorithmus"),
                    displayText: "de.wikipedia.org"
                ))
            ),
            block(
                5,
                "link",
                "Link",
                .link(CoursewareExternalLink(
                    title: "Unsicherer Link (http)",
                    url: nil,
                    displayText: "http://example.org/unsicher"
                ))
            ),
            block(6, "link", "Link", .internalLink(title: "Weiter zu den AVL-Bäumen", targetId: "9")),
            block(
                7,
                "date",
                "Termin",
                .date(SnapshotFixtures.pinnedNow.addingTimeInterval(3 * 86_400), style: .countdown)
            ),
            block(8, "date", "Termin", .date(SnapshotFixtures.pinnedNow.addingTimeInterval(40 * 86_400), style: .date)),
            block(9, "typewriter", "Schreibmaschine", .typewriter(text: "Programmieren ist Problemlösen.")),
            block(10, "document", "Dokument", .file(CoursewareFileBlock(title: "Vorlesungsskript", fileId: fileId))),
            block(
                11,
                "download",
                "Download",
                .file(CoursewareFileBlock(title: "Übungsblatt 1", info: "Abgabe bis Freitag", fileId: fileId))
            ),
            block(12, "audio", "Audio", .media(CoursewareMediaBlock(kind: .audio, title: "Begrüßung", fileId: fileId))),
            block(
                13,
                "video",
                "Video",
                .media(CoursewareMediaBlock(kind: .video, title: "Demo-Video", fileId: fileId))
            ),
            block(
                14,
                "embed",
                "Embed",
                .link(CoursewareExternalLink(
                    title: "Einführungsvideo",
                    url: URL(string: "https://www.youtube.com/watch?v=x"),
                    displayText: "www.youtube.com",
                    provider: "youtube"
                ))
            ),
            block(15, "timeline", "Zeitstrahl", .timeline([
                CoursewareTimelineItem(
                    date: "1936-01-01",
                    time: "",
                    title: "Turingmaschine",
                    description: "Alan Turing beschreibt ein Rechenmodell."
                ),
                CoursewareTimelineItem(
                    date: "1945-01-01",
                    time: "",
                    title: "Von-Neumann-Architektur",
                    description: "Speicherprogrammierter Rechner."
                )
            ])),
            block(16, "folder", "Dateiordner", .folder(title: "Material zum Kurs", files: [
                CoursewareFolderFile(id: fileId, name: "skript.pdf", mimeType: "application/pdf", filesize: 632),
                CoursewareFolderFile(id: fileId, name: "video.mp4", mimeType: "video/mp4", filesize: 3_775_729)
            ])),
            block(17, "table-of-contents", "Inhaltsverzeichnis", .tableOfContents(title: "Inhalt"))
        ])])
    ])

    static let fallbackPage = CoursewarePage(id: "4", title: "Abschnitte und weitere Blöcke", containers: [
        CoursewareContainer(id: "4", kind: .accordion, sections: [
            CoursewareSection(
                name: "Grundbegriffe",
                blocks: [block(24, "key-point", "Merksatz", .keyPoint(text: "Variable, Schleife, Bedingung."))]
            ),
            CoursewareSection(
                name: "Beispiele",
                blocks: [block(
                    25,
                    "code",
                    "Quelltext",
                    .code(content: "for i in range(3): print(i)", language: "python")
                )]
            )
        ]),
        CoursewareContainer(id: "5", kind: .tabs, sections: [
            CoursewareSection(
                name: "Theorie",
                blocks: [block(26, "typewriter", "Text", .typewriter(text: "Theorieteil im Reiter."))]
            ),
            CoursewareSection(
                name: "Praxis",
                blocks: [block(27, "key-point", "Merksatz", .keyPoint(text: "Praxisteil im Reiter."))]
            )
        ]),
        CoursewareContainer(id: "6", kind: .list, sections: [CoursewareSection(name: "", blocks: [
            block(
                29,
                "confirm",
                "Bestätigung",
                .fallback(CoursewareFallback(
                    reason: .confirm,
                    blockType: "confirm",
                    text: "Ich habe das Kapitel gelesen."
                ))
            ),
            block(30, "chart", "Diagramm", .fallback(CoursewareFallback(reason: .unsupportedType, blockType: "chart"))),
            block(35, "lti", "", .fallback(CoursewareFallback(reason: .unsupportedType, blockType: "lti")))
        ])])
    ], omittedBlockCount: 3)
}
