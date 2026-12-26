//
//  SmallUXFixesTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Composer prefixes and draft protection, the failed scan upload, the
//  OCR continuation and the app-switcher cover.
//

@testable import StudApp
import StudIpCore
import SwiftUI
import UIKit
import XCTest

@MainActor
final class SmallUXFixesTests: XCTestCase {
    // MARK: - Composer

    func test_replyToGermanReply_addsNoSecondPrefix() {
        let prefixes = MessageComposerViewModel.replyPrefixes
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "AW: Klausur", prefix: "Re: ", recognizing: prefixes),
            "AW: Klausur"
        )
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "aw:Klausur", prefix: "Re: ", recognizing: prefixes),
            "aw:Klausur"
        )
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "RE: Klausur", prefix: "Re: ", recognizing: prefixes),
            "RE: Klausur"
        )
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "Klausur", prefix: "Re: ", recognizing: prefixes),
            "Re: Klausur"
        )
        // "Aware" starts with "aw" but not with the marker "aw:".
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "Aware", prefix: "Re: ", recognizing: prefixes),
            "Re: Aware"
        )
    }

    func test_forwardOfGermanForward_addsNoSecondPrefix() {
        let prefixes = MessageComposerViewModel.forwardPrefixes
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "WG: Info", prefix: "Fwd: ", recognizing: prefixes),
            "WG: Info"
        )
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "FW: Info", prefix: "Fwd: ", recognizing: prefixes),
            "FW: Info"
        )
        XCTAssertEqual(
            MessageComposerViewModel.prefillSubject(for: "Info", prefix: "Fwd: ", recognizing: prefixes),
            "Fwd: Info"
        )
    }

    func test_cancelAsks_onlyOnceTheUserWrote() {
        let viewModel = MessageComposerViewModel(initialSubject: "Re: Klausur", initialBody: "")
        XCTAssertFalse(viewModel.hasUnsavedText)
        viewModel.body = "Danke!"
        XCTAssertTrue(viewModel.hasUnsavedText)
        viewModel.body = "  "
        XCTAssertFalse(viewModel.hasUnsavedText)
        viewModel.subject = "Re: Klausur – Frage"
        XCTAssertTrue(viewModel.hasUnsavedText)

        let new = MessageComposerViewModel()
        new.addRecipient(UserSummary(id: "u-2", orgId: "org", username: "", formattedName: "Lisa Müller"))
        XCTAssertTrue(new.hasUnsavedText, "picked people count as well")

        let lecturer = LecturerComposerViewModel(mode: .announcement)
        XCTAssertFalse(lecturer.hasUnsavedText)
        lecturer.body = "Text"
        XCTAssertTrue(lecturer.hasUnsavedText)
    }

    // MARK: - Scan upload

    func test_failedScanUpload_keepsTheFile() async throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("scan-upload-test.pdf")
        try Data("%PDF-1.4".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let folder = Folder(
            id: "f1", orgId: "scan-org", folderType: "StandardFolder", name: "Uploads",
            isWritable: true, mkdate: Date(), chdate: Date()
        )
        let uploads = FolderUploads(
            service: FileUploadService(clientProvider: { _ in throw URLError(.notConnectedToInternet) })
        )

        let uploaded = await uploads.upload(.init(url: fileURL, mimeType: "application/pdf", folder: folder))

        XCTAssertFalse(uploaded)
        XCTAssertFalse(uploads.isRunning)
        XCTAssertNotNil(uploads.errorKey)
        XCTAssertNotNil(uploads.unsentScan)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        // Share sheet closed without sharing: the scan is offered again.
        uploads.dismissError()
        uploads.offerScanAgain()
        XCTAssertNotNil(uploads.errorKey)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        // Shared or discarded: it is gone and nothing asks again.
        uploads.discardScan()
        uploads.offerScanAgain()
        XCTAssertNil(uploads.errorKey)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    /// The document picker hands over a copy that nobody else removes.
    func test_pickedCopy_isRemovedAfterTheUpload() async throws {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("picked-copy.pdf")
        try Data("%PDF-1.4".utf8).write(to: fileURL)
        let uploads = FolderUploads(
            service: FileUploadService(clientProvider: { _ in throw URLError(.notConnectedToInternet) })
        )
        let folder = Folder(
            id: "f1", orgId: "scan-org", folderType: "StandardFolder", name: "Uploads",
            isWritable: true, mkdate: Date(), chdate: Date()
        )

        await uploads.uploadPicked(fileURL: fileURL, mimeType: "application/pdf", to: folder)

        XCTAssertNotNil(uploads.errorKey)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func test_refusedUpload_saysWhy() async {
        let uploads = FolderUploads(
            service: FileUploadService(clientProvider: { _ in throw URLError(.notConnectedToInternet) })
        )
        let folder = Folder(
            id: "f1", orgId: "scan-org", folderType: "StandardFolder", name: "Uploads",
            isWritable: false, mkdate: Date(), chdate: Date()
        )
        await uploads.upload(fileURL: URL(fileURLWithPath: "/dev/null"), mimeType: "application/pdf", to: folder)
        XCTAssertEqual(uploads.errorKey, "feat.files.upload.error.forbidden")
    }

    func test_browseOnlyFolder_offersNoUpload() {
        let folder = Folder(
            id: "f1", orgId: "scan-org", folderType: "StandardFolder", name: "Uploads",
            isWritable: true, mkdate: Date(), chdate: Date()
        )
        let viewModel = FolderTreeViewModel(
            source: .subfolder(folderId: "f1"),
            initialState: .loaded(folders: [], fileRefs: []),
            currentFolder: folder
        )
        XCTAssertFalse(viewModel.canUpload)
    }

    // MARK: - OCR

    /// Vision rejects a 1×1 page. It may report that through the request's
    /// completion handler *and* by throwing from `perform`; a continuation
    /// resumed from both crashes the app.
    func test_unreadablePage_failsOnce() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        do {
            let text = try await DocumentOCRService().recognizeText(in: image)
            XCTAssertEqual(text, "")
        } catch {
            // Rejected once – the expected outcome.
        }
    }

    // MARK: - Polar area chart

    func test_polarAreaChart_ofZeros_hasFiniteRadii() {
        XCTAssertEqual(CoursewareChartView.polarRadius(of: 0, maximum: 0), 0.05)
        XCTAssertEqual(CoursewareChartView.polarRadius(of: -5, maximum: 10), 0.5)
        XCTAssertEqual(CoursewareChartView.polarRadius(of: 10, maximum: 10), 1)
    }

    // MARK: - App-switcher cover

    func test_cover_sitsAboveSheetsAndAlerts() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let shield = PrivacyShield()
        shield.attach(to: scene)
        let window = try XCTUnwrap(shield.window)
        defer { window.isHidden = true }

        XCTAssertTrue(window.isHidden)
        XCTAssertGreaterThan(window.windowLevel, .alert)
        // Sheets are presented inside the app's window, below the cover
        // (the running app's own cover window aside).
        for appWindow in scene.windows
            where appWindow.rootViewController is UIHostingController<PrivacySnapshotCover> == false {
            XCTAssertLessThan(appWindow.windowLevel, window.windowLevel)
        }

        shield.setVisible(true)
        XCTAssertFalse(window.isHidden)
        shield.setVisible(false)
        XCTAssertTrue(window.isHidden)
    }
}
