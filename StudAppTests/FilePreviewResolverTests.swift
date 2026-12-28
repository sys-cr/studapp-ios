//
//  FilePreviewResolverTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class FilePreviewResolverTests: XCTestCase {
    private struct LoadError: Error {}

    private let baseUrl = URL(string: "https://studip.example.org/jsonapi.php/v1/")!

    private func fileRef(_ id: String) -> FileRef {
        FileRef(id: id, orgId: "org", folderId: "folder", name: "\(id).pdf", mkdate: Date(), chdate: Date())
    }

    func test_resolvePublishesItemWithBaseUrl() async {
        let resolver = FilePreviewResolver(loadBaseUrl: { self.baseUrl })
        await resolver.resolve(self.fileRef("a"))
        XCTAssertEqual(resolver.item?.fileRef.id, "a")
        XCTAssertEqual(resolver.item?.jsonApiBaseUrl, self.baseUrl)
        XCTAssertNil(resolver.errorKey)
    }

    func test_baseUrlIsLoadedOnlyOnce() async {
        var loads = 0
        let resolver = FilePreviewResolver(loadBaseUrl: {
            loads += 1
            return self.baseUrl
        })
        await resolver.resolve(self.fileRef("a"))
        await resolver.resolve(self.fileRef("b"))
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(resolver.item?.fileRef.id, "b")
    }

    func test_missingSessionReportsNoUrl() async {
        let resolver = FilePreviewResolver(loadBaseUrl: { nil })
        await resolver.resolve(self.fileRef("a"))
        XCTAssertNil(resolver.item)
        XCTAssertEqual(resolver.errorKey, "feat.files.download.error.auth")
    }

    func test_loadFailureReportsNetworkError() async {
        let resolver = FilePreviewResolver(loadBaseUrl: { throw LoadError() })
        await resolver.resolve(self.fileRef("a"))
        XCTAssertNil(resolver.item)
        XCTAssertEqual(resolver.errorKey, "feat.files.download.error.network")
    }

    func test_itemIdentityIsOrgAndFileId() throws {
        let first = FilePreviewResolver.Item(fileRef: self.fileRef("a"), jsonApiBaseUrl: self.baseUrl)
        let other = try FilePreviewResolver.Item(
            fileRef: self.fileRef("a"),
            jsonApiBaseUrl: XCTUnwrap(URL(string: "https://other.example.org/"))
        )
        XCTAssertEqual(first.id, "org/a")
        XCTAssertEqual(first, other)
    }

    // MARK: - Save to Files

    func test_openPreviews_andSaveAsksForTheExport() async {
        let resolver = FilePreviewResolver(loadBaseUrl: { self.baseUrl })
        await resolver.resolve(self.fileRef("a"))
        XCTAssertEqual(resolver.item?.intent, .preview)
        await resolver.resolve(self.fileRef("a"), intent: .save)
        XCTAssertEqual(resolver.item?.intent, .save)
        XCTAssertEqual(resolver.item?.fileRef.id, "a")
    }

    /// A save from the row menu must open a fresh sheet even while the same
    /// file is previewed, so the export starts on load.
    func test_saveIsADifferentSheetThanThePreview() {
        let preview = FilePreviewResolver.Item(fileRef: self.fileRef("a"), jsonApiBaseUrl: self.baseUrl)
        let save = FilePreviewResolver.Item(fileRef: self.fileRef("a"), jsonApiBaseUrl: self.baseUrl, intent: .save)
        XCTAssertEqual(save.id, "org/a/save")
        XCTAssertNotEqual(preview, save)
    }

    /// The export copies the cached file, which stays in the app's cache.
    /// The mode has no successor to read, hence the deprecation mark.
    @available(iOS, deprecated: 14.0)
    func test_exportPicker_copiesTheLocalFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("export-test.pdf")
        try Data("%PDF-1.4".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let picker = DocumentExportPicker.makePicker(for: url)
        XCTAssertEqual(picker.documentPickerMode, .exportToService)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func test_saveStrings_areLocalized() throws {
        try LocalizedTable.assertTranslated("feat.files.save_to_files")
        try LocalizedTable.assertTranslated("feat.files.save_to_files.a11y_hint")
        try LocalizedTable.assertTranslated("feat.files.save_to_files.done")
    }
}
