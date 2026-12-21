//
//  ScannedDocumentExport.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Turns a scan into a shareable / uploadable file: all pages as one
//  PDF, or the recognized text as plain text. Rendering is on-device.
//

import UIKit

/// File format the user picks for a finished scan.
nonisolated enum ScanOutputFormat: String, CaseIterable, Identifiable {
    case pdf
    case text

    var id: String {
        self.rawValue
    }

    var fileExtension: String {
        switch self {
        case .pdf: "pdf"
        case .text: "txt"
        }
    }

    var mimeType: String {
        switch self {
        case .pdf: "application/pdf"
        case .text: "text/plain"
        }
    }
}

/// PDF assembly and temporary-file export for scanned documents.
nonisolated enum ScannedDocumentExport {
    /// A4 in PDF points; every scanned page is fitted onto one sheet.
    static let pageSize = CGSize(width: 595, height: 842)

    /// Longest edge of an embedded page image in pixels (about 200 dpi
    /// on A4) – keeps multi-page scans well below the upload limit.
    static let maxImageDimension: CGFloat = 2_000

    /// JPEG quality of the embedded page images.
    static let jpegQuality: CGFloat = 0.7

    /// Renders `pages` into one PDF, one page per image, each image
    /// aspect-fitted and centered on an A4 page. Empty input → empty data.
    static func renderPDF(pages: [UIImage]) -> Data {
        guard pages.isEmpty == false else { return Data() }
        let bounds = CGRect(origin: .zero, size: Self.pageSize)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        return renderer.pdfData { context in
            for page in pages {
                context.beginPage()
                let image = Self.compressed(page)
                image.draw(in: Self.aspectFitRect(for: image.size, in: bounds))
            }
        }
    }

    /// Writes the scan in `format` to a new file in `directory` and
    /// returns its URL. The caller deletes the file when done.
    static func writeFile(
        _ result: DocumentScanResult,
        format: ScanOutputFormat,
        baseName: String,
        directory: URL = FileManager.default.temporaryDirectory,
        date: Date = Date()
    ) throws -> URL {
        let url = directory.appendingPathComponent(
            Self.fileName(baseName: baseName, format: format, date: date)
        )
        let data: Data = switch format {
        case .pdf: result.pdfData
        case .text: Data(result.concatenatedText.utf8)
        }
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    /// `<baseName> 2026-09-18 14-05.pdf` – sortable, no path separators.
    static func fileName(baseName: String, format: ScanOutputFormat, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return "\(baseName) \(formatter.string(from: date)).\(format.fileExtension)"
    }

    // MARK: - Helpers

    static func aspectFitRect(for imageSize: CGSize, in bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    /// Downscales to ``maxImageDimension`` and re-encodes as JPEG so the
    /// PDF embeds compressed image data instead of raw camera pixels.
    private static func compressed(_ image: UIImage) -> UIImage {
        let longest = max(image.size.width * image.scale, image.size.height * image.scale)
        let factor = longest > Self.maxImageDimension ? Self.maxImageDimension / longest : 1
        let target = CGSize(
            width: (image.size.width * image.scale * factor).rounded(),
            height: (image.size.height * image.scale * factor).rounded()
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = scaled.jpegData(compressionQuality: Self.jpegQuality),
              let decoded = UIImage(data: jpeg)
        else {
            return scaled
        }
        return decoded
    }
}
