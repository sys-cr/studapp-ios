//
//  FolderUploads.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The uploads of the files tab. They belong to the tab and not to a folder,
//  so progress and a failure still show after the person left the folder.
//

import Foundation
import StudIpCore
import StudIpUI
import SwiftUI
import UniformTypeIdentifiers

@Observable
@MainActor
final class FolderUploads {
    /// A scan on its way or refused. Its file is the user's only copy, so it
    /// stays until the server has it or they shared or discarded it.
    struct UnsentScan: Identifiable, Equatable {
        let url: URL
        let mimeType: String
        let folder: Folder
        var id: URL {
            self.url
        }
    }

    private(set) var isRunning = false

    /// Goes up with every stored file, so open folders know to load again.
    private(set) var storedCount = 0

    /// Translation key for the last failure. `nil` = nothing to tell.
    private(set) var errorKey: String?

    private(set) var unsentScan: UnsentScan?

    private let service: FileUploadService

    init(service: FileUploadService) {
        self.service = service
    }

    /// Uploads a local file and returns whether the server has it now.
    @discardableResult
    func upload(fileURL: URL, mimeType: String, to folder: Folder) async -> Bool {
        self.errorKey = nil
        self.isRunning = true
        defer { self.isRunning = false }
        do {
            _ = try await self.service.upload(fileURL: fileURL, to: folder, mimeType: mimeType)
            self.storedCount += 1
            return true
        } catch {
            self.errorKey = Self.errorKey(for: error)
            return false
        }
    }

    /// Uploads a file the document picker copied for the app and removes the
    /// copy afterwards; the original stays where it was picked.
    @discardableResult
    func uploadPicked(fileURL: URL, mimeType: String, to folder: Folder) async -> Bool {
        defer { try? FileManager.default.removeItem(at: fileURL) }
        return await self.upload(fileURL: fileURL, mimeType: mimeType, to: folder)
    }

    /// Uploads a scan written to `tmp` for this purpose and removes the file
    /// once the server has it.
    @discardableResult
    func upload(_ scan: UnsentScan) async -> Bool {
        self.unsentScan = scan
        let stored = await self.upload(fileURL: scan.url, mimeType: scan.mimeType, to: scan.folder)
        if stored { self.discardScan() }
        return stored
    }

    func discardScan() {
        if let scan = self.unsentScan { try? FileManager.default.removeItem(at: scan.url) }
        self.unsentScan = nil
        self.errorKey = nil
    }

    func dismissError() {
        self.errorKey = nil
    }

    /// Offers a scan again that is still here after the share sheet closed.
    func offerScanAgain() {
        guard self.unsentScan != nil else { return }
        self.errorKey = "feat.files.scan.upload_failed.kept"
    }

    private static func errorKey(for error: any Error) -> String {
        switch error as? FileUploadService.UploadError {
        case .folderNotWritable: "feat.files.upload.error.forbidden"
        case .mimeTypeNotAllowed: "feat.files.upload.error.mime"
        case .fileTooLarge: "feat.files.upload.error.too_large"
        case .fileNotReadable: "feat.files.upload.error.read"
        case .decodeFailed, .transport, .server, nil: "feat.files.upload.error.network"
        }
    }
}

// MARK: - Presentation

extension View {
    /// Shows progress and failures of the tab's uploads above any folder.
    func folderUploadPresentation(_ uploads: FolderUploads) -> some View {
        self.modifier(FolderUploadPresentation(uploads: uploads))
    }
}

private struct FolderUploadPresentation: ViewModifier {
    let uploads: FolderUploads

    @State private var sharedScan: FolderUploads.UnsentScan?

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                if self.uploads.isRunning { self.progress }
            }
            .alert(
                Text("feat.files.upload.error.title"),
                isPresented: Binding(
                    get: { self.uploads.errorKey != nil },
                    set: { if $0 == false { self.uploads.dismissError() } }
                ),
                actions: { self.alertActions },
                message: {
                    Text(LocalizedStringKey(self.uploads.errorKey ?? "feat.files.upload.error.network"))
                }
            )
            .sheet(
                item: self.$sharedScan,
                onDismiss: { self.uploads.offerScanAgain() },
                content: { scan in
                    FileShareSheet(
                        url: scan.url,
                        utType: UTType(mimeType: scan.mimeType) ?? .data,
                        onShared: { self.uploads.discardScan() }
                    )
                }
            )
    }

    private var progress: some View {
        HStack(spacing: Spacing.s) {
            ProgressView()
            Text("feat.files.upload.in_progress")
                .font(StudAppFont.footnote)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .background(.regularMaterial, in: Capsule())
        .padding(.bottom, Spacing.s)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var alertActions: some View {
        if let scan = self.uploads.unsentScan {
            Button("feat.files.scan.upload_failed.retry") { Task { await self.uploads.upload(scan) } }
            Button("feat.files.scan.upload_failed.share") { self.sharedScan = scan }
            Button("feat.files.scan.upload_failed.discard", role: .destructive) { self.uploads.discardScan() }
        } else {
            Button("feat.files.upload.error.dismiss", role: .cancel) {}
        }
    }
}
