//
//  DocumentScannerSheet.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Self-contained sheet that runs the document-scanner camera, OCRs
//  the result on-device and renders all pages into one PDF. The user
//  picks PDF or plain text and shares the file or – inside a writable
//  course folder – uploads it there directly.
//
//  Trigger:
//   - `FolderTreeView` action menu (with upload when the folder is
//     writable), and the files tab menu (share only).
//

import OSLog
import StudIpUI
import SwiftUI
import Vision
import VisionKit

/// Three-phase state machine: camera → ocr → result.
struct DocumentScannerSheet: View {
    let onDismiss: () -> Void

    /// Hands a finished scan file (URL, MIME type) to the folder's upload
    /// path. `nil` outside a writable folder – the sheet then only shares.
    var onUpload: ((URL, String) -> Void)?

    @State private var phase: Phase = .camera
    @State private var format: ScanOutputFormat = .pdf
    @State private var exportFailed = false
    /// PDF written once per scan for the share sheet; removed on close.
    @State private var sharedPDFURL: URL?

    private static let ocrService = DocumentOCRService()
    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.files.ocr.sheet"
    )

    private enum Phase: Equatable {
        case camera
        case ocr(VNDocumentCameraScan)
        case result(DocumentScanResult)
        case error(LocalizedStringResource)

        static func == (lhs: Phase, rhs: Phase) -> Bool {
            switch (lhs, rhs) {
            case (.camera, .camera): true
            case (.ocr, .ocr): true
            case (.result, .result): true
            case (.error, .error): true
            default: false
            }
        }
    }

    var body: some View {
        Group {
            switch self.phase {
            case .camera:
                self.cameraView
            case let .ocr(scan):
                // Bound to the view, so closing the sheet ends the work.
                self.ocrLoading.task { await self.runOCR(for: scan) }
            case let .result(scanResult):
                self.resultView(scanResult)
            case let .error(messageKey):
                self.errorView(messageKey: messageKey)
            }
        }
        // Only the buttons close a scan; a swipe would lose it.
        .interactiveDismissDisabled(self.holdsScan)
        .onDisappear {
            if let url = self.sharedPDFURL {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private var holdsScan: Bool {
        switch self.phase {
        case .ocr, .result: true
        case .camera, .error: false
        }
    }

    // MARK: - Sub-views

    private var cameraView: some View {
        DocumentScannerView(
            onCompleted: { scan in
                self.phase = .ocr(scan)
            },
            onCancelled: { error in
                if let error {
                    Self.logger.error(
                        "Scanner cancelled with error: \(error.localizedDescription, privacy: .public)"
                    )
                    self.phase = .error("feat.files.scan.error.camera")
                } else {
                    self.onDismiss()
                }
            }
        )
        .ignoresSafeArea()
    }

    private var ocrLoading: some View {
        VStack(spacing: Spacing.l) {
            ProgressView()
                .controlSize(.large)
            Text("feat.files.scan.ocr.in_progress")
                .font(StudAppFont.body)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resultView(_ scanResult: DocumentScanResult) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("feat.files.scan.result.summary \(scanResult.pageCount)")
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                    Text(verbatim: scanResult.concatenatedText)
                        .font(StudAppFont.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.bottom, Spacing.xl)
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.l)
            }
            .safeAreaInset(edge: .bottom) {
                self.exportBar(scanResult)
            }
            .navigationTitle(Text("feat.files.scan.result.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .cancel) {
                        self.onDismiss()
                    } label: {
                        Text("feat.files.scan.result.close")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    self.shareButton(scanResult)
                }
            }
            .alert(
                Text("feat.files.scan.export.error.title"),
                isPresented: self.$exportFailed,
                actions: { Button("feat.files.scan.error.dismiss", role: .cancel) {} },
                message: { Text("feat.files.scan.export.error.message") }
            )
        }
    }

    /// Format picker plus, inside a writable folder, the upload button.
    private func exportBar(_ scanResult: DocumentScanResult) -> some View {
        VStack(spacing: Spacing.m) {
            Picker("feat.files.scan.format.label", selection: self.$format) {
                Text("feat.files.scan.format.pdf").tag(ScanOutputFormat.pdf)
                Text("feat.files.scan.format.text").tag(ScanOutputFormat.text)
            }
            .pickerStyle(.segmented)
            if self.onUpload != nil {
                Button {
                    self.upload(scanResult)
                } label: {
                    Label("feat.files.scan.upload.action", systemImage: "icloud.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(Spacing.l)
        .background(.bar)
    }

    @ViewBuilder
    private func shareButton(_ scanResult: DocumentScanResult) -> some View {
        switch self.format {
        case .text:
            ShareLink(item: scanResult.concatenatedText)
        case .pdf:
            if let url = self.sharedPDFURL {
                ShareLink(item: url)
            }
        }
    }

    // MARK: - Export

    private func upload(_ scanResult: DocumentScanResult) {
        guard let onUpload, let url = self.exportFile(scanResult) else {
            self.exportFailed = true
            return
        }
        onUpload(url, self.format.mimeType)
        self.onDismiss()
    }

    /// Writes the scan in `format` (default: the selected one) to a new
    /// temporary file.
    private func exportFile(_ scanResult: DocumentScanResult, format: ScanOutputFormat? = nil) -> URL? {
        do {
            return try ScannedDocumentExport.writeFile(
                scanResult,
                format: format ?? self.format,
                baseName: String(localized: "feat.files.scan.file.base_name")
            )
        } catch {
            Self.logger.error("Scan export failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func errorView(messageKey: LocalizedStringResource) -> some View {
        VStack(spacing: Spacing.l) {
            StudAppErrorState(
                title: "feat.files.scan.error.title",
                message: messageKey,
                retry: .init("feat.files.scan.error.dismiss") {
                    await MainActor.run { self.onDismiss() }
                }
            )
        }
    }

    // MARK: - OCR

    private func runOCR(for scan: VNDocumentCameraScan) async {
        do {
            let result = try await Self.ocrService.recognize(scan)
            guard Task.isCancelled == false else { return }
            self.sharedPDFURL = self.exportFile(result, format: .pdf)
            self.phase = .result(result)
        } catch {
            guard Task.isCancelled == false else { return }
            // Errors are logged in the service; the user-facing
            // message stays generic to avoid leaking model details.
            self.phase = .error("feat.files.scan.error.ocr")
        }
    }
}
