//
//  FolderAndFileRefTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mapping JSON:API → Folder / FileRef domain
//  + path-traversal protection at the domain boundary.
//

@testable import StudIpCore
import XCTest

final class FolderAndFileRefTests: StudIpTestCase {
    // MARK: - Folder

    func test_folder_fromResource_mapsAllAttributes() {
        let resource = FolderResource(
            id: "f1",
            folderType: "StandardFolder",
            name: "Vorlesungsmaterial",
            description: "Skripte und Folien",
            isReadable: true,
            isWritable: false,
            isEmpty: false,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000),
            parentId: "root-1",
            rangeId: "course-42",
            rangeType: "courses"
        )

        let folder = Folder.from(resource: resource, orgId: "nord")

        XCTAssertEqual(folder.id, "f1")
        XCTAssertEqual(folder.orgId, "nord")
        XCTAssertEqual(folder.parentId, "root-1")
        XCTAssertEqual(folder.rangeId, "course-42")
        XCTAssertEqual(folder.rangeType, "courses")
        XCTAssertEqual(folder.folderType, "StandardFolder")
        XCTAssertEqual(folder.name, "Vorlesungsmaterial")
        XCTAssertEqual(folder.description, "Skripte und Folien")
        XCTAssertTrue(folder.isReadable)
        XCTAssertFalse(folder.isWritable)
        XCTAssertTrue(folder.belongsToCourse)
        XCTAssertFalse(folder.isRoot)
    }

    func test_folder_sanitizesPathTraversalInName() {
        let resource = FolderResource(
            id: "evil",
            folderType: "StandardFolder",
            name: "../../etc/passwd",
            mkdate: Date(),
            chdate: Date()
        )

        let folder = Folder.from(resource: resource, orgId: "nord")

        XCTAssertFalse(
            folder.name.contains("/"),
            "Path separator must be removed from folder names"
        )
        XCTAssertNil(folder.name.range(of: ".."))
    }

    func test_folder_isRoot_whenParentIsNil() {
        let folder = Folder(
            id: "root",
            orgId: "nord",
            parentId: nil,
            folderType: "RootFolder",
            name: "Root",
            mkdate: Date(),
            chdate: Date()
        )

        XCTAssertTrue(folder.isRoot)
    }

    // MARK: - Decoder (kebab-case + relationship surfacing)

    func test_folder_decoder_acceptsRelationshipKeys() throws {
        let json = """
        {
          "id": "f1",
          "folder-type": "StandardFolder",
          "name": "Vorlesungsmaterial",
          "description": null,
          "is-readable": true,
          "is-writable": false,
          "is-empty": false,
          "mkdate": "2026-04-01T00:00:00+02:00",
          "chdate": "2026-04-01T00:00:00+02:00",
          "parent-id": "root-1",
          "range-id": "course-42",
          "range-type": "courses"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let resource = try decoder.decode(FolderResource.self, from: json)

        XCTAssertEqual(resource.parentId, "root-1")
        XCTAssertEqual(resource.rangeId, "course-42")
        XCTAssertEqual(resource.rangeType, "courses")
        XCTAssertTrue(resource.isReadable)
    }

    // MARK: - FileRef

    func test_fileRef_fromResource_mapsAllAttributes() throws {
        let resource = FileRefResource(
            id: "fr1",
            name: "Skript.pdf",
            description: "Vorlesungs-Skript Woche 1",
            filesize: 1_234_567,
            mimeType: "application/pdf",
            downloads: 42,
            isReadable: true,
            isDownloadable: true,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000),
            downloadUrl: "https://studip.example/sendfile.php/fr1?token=abc",
            parentId: "folder-1"
        )

        let fileRef = try XCTUnwrap(FileRef.from(resource: resource, orgId: "nord"))

        XCTAssertEqual(fileRef.id, "fr1")
        XCTAssertEqual(fileRef.orgId, "nord")
        XCTAssertEqual(fileRef.folderId, "folder-1")
        XCTAssertEqual(fileRef.name, "Skript.pdf")
        XCTAssertEqual(fileRef.filesize, 1_234_567)
        XCTAssertEqual(fileRef.mimeType, "application/pdf")
        XCTAssertTrue(fileRef.isDownloadable)
        XCTAssertEqual(
            fileRef.downloadUrl,
            "https://studip.example/sendfile.php/fr1?token=abc"
        )
    }

    func test_fileRef_sanitizesPathTraversalInName() throws {
        let resource = FileRefResource(
            id: "evil",
            name: "../../../etc/passwd",
            mkdate: Date(),
            chdate: Date(),
            parentId: "folder-1"
        )

        let fileRef = try XCTUnwrap(FileRef.from(resource: resource, orgId: "nord"))

        XCTAssertFalse(fileRef.name.contains("/"))
        XCTAssertNil(fileRef.name.range(of: ".."))
    }

    func test_fileRef_returnsNilWithoutFolder() {
        // A FileRef without a parent is invalid in the Stud.IP model –
        // the mapper drops the record rather than persisting with a
        // broken FK.
        let resource = FileRefResource(
            id: "orphan",
            name: "x.pdf",
            mkdate: Date(),
            chdate: Date(),
            parentId: nil
        )

        let fileRef = FileRef.from(resource: resource, orgId: "nord")

        XCTAssertNil(fileRef)
    }

    func test_fileRef_pathContextOverridesParentId() throws {
        let resource = FileRefResource(
            id: "fr1",
            name: "x.pdf",
            mkdate: Date(),
            chdate: Date(),
            parentId: "embedded-parent"
        )

        let fileRef = try XCTUnwrap(FileRef.from(
            resource: resource,
            orgId: "nord",
            folderId: "explicit-context"
        ))

        XCTAssertEqual(fileRef.folderId, "explicit-context")
    }

    func test_fileRef_isDownloadableDefaultsFalseWhenServerSilent() throws {
        // `is-downloadable` is conditional in the server schema – when
        // missing we defensively assume "not allowed" (server authority:
        // when in doubt, block).
        let resource = FileRefResource(
            id: "fr1",
            name: "x.pdf",
            isReadable: nil,
            isDownloadable: nil,
            mkdate: Date(),
            chdate: Date(),
            parentId: "f"
        )

        let fileRef = try XCTUnwrap(FileRef.from(resource: resource, orgId: "nord"))

        XCTAssertFalse(fileRef.isDownloadable)
        XCTAssertFalse(fileRef.isReadable)
    }

    // MARK: - Decoder (meta-block surfacing)

    func test_fileRef_decoder_picksDownloadUrlFromMetaKey() throws {
        // The JsonApiClient decoder flattens `meta.<key>` as `meta-<key>`
        // into the resource representation. The CodingKey
        // `case downloadUrl = "meta-download-url"` reads from there.
        // Here we simulate the already-flattened representation – an
        // end-to-end test with a wire sample lives in JsonApiClientTests.
        let json = """
        {
          "id": "fr1",
          "name": "x.pdf",
          "description": null,
          "filesize": 1024,
          "mime-type": "application/pdf",
          "downloads": 0,
          "is-readable": true,
          "is-downloadable": true,
          "mkdate": "2026-04-01T00:00:00+02:00",
          "chdate": "2026-04-01T00:00:00+02:00",
          "meta-download-url": "https://studip.example/sendfile.php/fr1",
          "parent-id": "folder-1"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let resource = try decoder.decode(FileRefResource.self, from: json)

        XCTAssertEqual(
            resource.downloadUrl,
            "https://studip.example/sendfile.php/fr1"
        )
        XCTAssertEqual(resource.parentId, "folder-1")
    }
}
