//
//  DocumentScanner.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Document scanner with on-device OCR and PDF assembly.
//
//  Architecture:
//   - ``DocumentScannerView`` – UIKit bridge for
//     `VNDocumentCameraViewController` (VisionKit). Fourth UIKit
//     island after `QLPreviewController`, `FileProviderUIExtension`,
//     and `UIDocumentPickerViewController`; VisionKit has no pure-
//     SwiftUI alternative on iOS 17.
//   - ``DocumentOCRService`` – `Vision` framework wrapper that takes
//     scanned `UIImage`s and produces recognized text. On-device only
//     (`usesCPUOnly = false` for Neural-Engine acceleration, but no
//     network call ever leaves the device).
//   - ``DocumentScanResult`` – value type carrying the recognized
//     text per page + all pages rendered into one PDF.
//
//  Privacy invariants (no PII, tenant isolation, no external trackers):
//   - **No network**. Vision and the PDF rendering run entirely
//     on-device. The only transfer is an explicit, user-triggered
//     upload into a course folder through `FileUploadService`.
//   - **No PII in logs**. The recognized text is **never** logged –
//     `OSLog` only sees page counts + error codes.
//   - **No cloud AI**. Neither Apple Cloud nor third-party AI is
//     involved; `VNRecognizeTextRequest` with
//     `recognitionLevel = .accurate` runs locally on the Neural Engine
//     where available, falling back to CPU on older hardware.
//

import OSLog
import SwiftUI
import UIKit
import Vision
import VisionKit

// MARK: - Result

/// Output of a successful scan + OCR run.
public struct DocumentScanResult: Sendable, Equatable {
    /// Recognized text per page (UTF-8). Order matches the scan order
    /// in `VNDocumentCameraViewController`.
    public let pages: [String]

    /// All scanned pages as one PDF (see ``ScannedDocumentExport``).
    public let pdfData: Data

    /// Number of pages the scanner produced. Equal to `pages.count`,
    /// but kept as an explicit property so the UI can render
    /// "X Seiten gescannt" without recomputing.
    public var pageCount: Int {
        self.pages.count
    }

    /// Concatenated text with two newlines between pages – the format
    /// the share / copy / save flow operates on.
    public nonisolated var concatenatedText: String {
        self.pages.joined(separator: "\n\n")
    }
}

// MARK: - UIKit bridge

/// SwiftUI wrapper around `VNDocumentCameraViewController`. Lifetime
/// matches the host sheet; on `Save` (UIKit) or `Cancel` the closure
/// fires and the host dismisses itself.
struct DocumentScannerView: UIViewControllerRepresentable {
    /// Delivered when the user taps the camera `Save` button. The
    /// caller is expected to start OCR via ``DocumentOCRService``.
    let onCompleted: (VNDocumentCameraScan) -> Void

    /// Delivered on `Cancel` or hardware error. Cancellation comes
    /// with `nil`; an actual error comes with the `Error` (logged
    /// PII-safely).
    let onCancelled: (Error?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCompleted: self.onCompleted, onCancelled: self.onCancelled)
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {
        // Stateless – no update logic.
    }

    // MARK: Coordinator

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let onCompleted: (VNDocumentCameraScan) -> Void
        private let onCancelled: (Error?) -> Void

        init(
            onCompleted: @escaping (VNDocumentCameraScan) -> Void,
            onCancelled: @escaping (Error?) -> Void
        ) {
            self.onCompleted = onCompleted
            self.onCancelled = onCancelled
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            self.onCompleted(scan)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            self.onCancelled(nil)
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: Error
        ) {
            self.onCancelled(error)
        }
    }
}

// MARK: - OCR service

/// On-device OCR worker. Actor-isolated so concurrent scan requests
/// (e.g. quick double-tap on the scan button) serialize cleanly.
public actor DocumentOCRService {
    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.files.ocr"
    )

    public init() {}

    /// Runs `VNRecognizeTextRequest` over the supplied scan. Returns
    /// the recognized text per page. Errors propagate so the caller
    /// can render an error state.
    ///
    /// Recognition level is `.accurate`; languages are de + en
    /// (matching the app's supported i18n locales). Custom words
    /// (e.g. lecturer names) are deliberately not added – that would
    /// require persisting PII.
    public func recognize(_ scan: VNDocumentCameraScan) async throws -> DocumentScanResult {
        var pages: [String] = []
        var images: [UIImage] = []
        for pageIndex in 0 ..< scan.pageCount {
            let image = scan.imageOfPage(at: pageIndex)
            let text = try await self.recognizeText(in: image)
            pages.append(text)
            images.append(image)
        }
        let pdfData = ScannedDocumentExport.renderPDF(pages: images)
        Self.logger.info(
            "OCR done: pageCount=\(pages.count, privacy: .public)"
        )
        return DocumentScanResult(pages: pages, pdfData: pdfData)
    }

    /// Vision's `perform` blocks until the page is read; it runs here
    /// instead of on a thread of the cooperative pool.
    private static let visionQueue = DispatchQueue(label: "de.studapp2.open.ocr", qos: .userInitiated)

    /// Runs OCR on a single page off the cooperative pool.
    func recognizeText(in image: UIImage) async throws -> String {
        guard let cgImage = image.cgImage else {
            throw DocumentOCRError.invalidImage
        }
        return try await withCheckedThrowingContinuation { continuation in
            Self.visionQueue.async {
                // One resume per page: `Result` settles either way.
                continuation.resume(with: Result { try Self.recognizeTextSynchronously(in: cgImage) })
            }
        }
    }

    /// Reads the text of one page. The request has no completion handler:
    /// Vision may call one *and* throw from `perform` for the same
    /// failure, which resumed the continuation twice and crashed. The
    /// results are read after `perform` returns instead.
    static func recognizeTextSynchronously(in cgImage: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["de-DE", "en-US"]
        request.usesLanguageCorrection = true
        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
            Self.logger.error("OCR perform failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}

/// Errors emitted by ``DocumentOCRService``.
public enum DocumentOCRError: Error, Sendable {
    /// `UIImage.cgImage` returned `nil` for one of the scanned pages.
    case invalidImage
}
