//
//  ScannedDocumentExportTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import PDFKit
@testable import StudApp
import UIKit
import XCTest

final class ScannedDocumentExportTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: self.directory)
        try super.tearDownWithError()
    }

    func test_renderPDF_producesOnePagePerScan() throws {
        let pages = [Self.image(.red), Self.image(.green, size: CGSize(width: 800, height: 400)), Self.image(.blue)]

        let data = ScannedDocumentExport.renderPDF(pages: pages)

        XCTAssertFalse(data.isEmpty)
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 3)
        let bounds = try XCTUnwrap(document.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(bounds.size, ScannedDocumentExport.pageSize)
    }

    func test_renderPDF_downscalesLargeCameraImages() {
        let large = Self.image(.gray, size: CGSize(width: 4_000, height: 3_000))

        let data = ScannedDocumentExport.renderPDF(pages: [large])

        XCTAssertEqual(PDFDocument(data: data)?.pageCount, 1)
        // Raw 4000x3000 RGBA would be ~48 MB; the embedded JPEG must stay small.
        XCTAssertLessThan(data.count, 2_000_000)
    }

    func test_renderPDF_emptyInput_returnsEmptyData() {
        XCTAssertTrue(ScannedDocumentExport.renderPDF(pages: []).isEmpty)
    }

    func test_aspectFitRect_centersInsidePage() {
        let bounds = CGRect(origin: .zero, size: ScannedDocumentExport.pageSize)
        let rect = ScannedDocumentExport.aspectFitRect(for: CGSize(width: 1_000, height: 500), in: bounds)
        XCTAssertEqual(rect.width, bounds.width, accuracy: 0.01)
        XCTAssertEqual(rect.midY, bounds.midY, accuracy: 0.01)
        XCTAssertLessThanOrEqual(rect.height, bounds.height)
    }

    func test_writeFile_pdfAndText() throws {
        let pdf = ScannedDocumentExport.renderPDF(pages: [Self.image(.red)])
        let result = DocumentScanResult(pages: ["Seite eins", "Seite zwei"], pdfData: pdf)
        let date = Date(timeIntervalSince1970: 1_790_000_000)

        let pdfURL = try ScannedDocumentExport.writeFile(
            result, format: .pdf, baseName: "Scan", directory: self.directory, date: date
        )
        let textURL = try ScannedDocumentExport.writeFile(
            result, format: .text, baseName: "Scan", directory: self.directory, date: date
        )

        XCTAssertEqual(pdfURL.pathExtension, "pdf")
        XCTAssertEqual(try Data(contentsOf: pdfURL), pdf)
        XCTAssertEqual(textURL.pathExtension, "txt")
        XCTAssertEqual(try String(contentsOf: textURL, encoding: .utf8), "Seite eins\n\nSeite zwei")
        XCTAssertFalse(pdfURL.lastPathComponent.contains("/"))
    }

    func test_formats_useUploadableMimeTypes() {
        XCTAssertEqual(ScanOutputFormat.pdf.mimeType, "application/pdf")
        XCTAssertEqual(ScanOutputFormat.text.mimeType, "text/plain")
    }

    private static func image(_ color: UIColor, size: CGSize = CGSize(width: 300, height: 400)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
