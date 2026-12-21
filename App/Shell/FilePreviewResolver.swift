//
//  FilePreviewResolver.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared file-tap handling for every screen that opens a file preview:
//  resolves the tenant's JSON:API base URL once, then publishes the sheet
//  item. The download itself runs inside ``FilePreviewSheet``.
//

import StudIpCore
import SwiftUI

/// Resolves a tapped file into a preview sheet item.
@Observable
@MainActor
final class FilePreviewResolver {
    /// What the sheet does once the file is loaded.
    enum Intent: String, Hashable {
        /// Shows the file.
        case preview
        /// Shows the file and opens the export to the Files app at once.
        case save
    }

    /// Sheet item for the preview. Identity is `(orgId, fileRef.id, intent)`,
    /// so the same file does not recreate the sheet while a different one,
    /// or a save from a row menu, does.
    struct Item: Identifiable, Hashable {
        let fileRef: FileRef
        let jsonApiBaseUrl: URL
        var intent: Intent = .preview

        var id: String {
            let file = "\(self.fileRef.orgId)/\(self.fileRef.id)"
            return self.intent == .preview ? file : "\(file)/\(self.intent.rawValue)"
        }

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.id == rhs.id
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(self.id)
        }
    }

    /// File currently previewed; the sheet is open while non-`nil`.
    var item: Item?

    /// Localization key of a failure before the sheet could open.
    var errorKey: String?

    /// Base URL of the active tenant, read once and then reused.
    private var cachedBaseUrl: URL?

    /// Returns the tenant base URL, `nil` without a session or org snapshot.
    private let loadBaseUrl: () async throws -> URL?

    init(loadBaseUrl: @escaping () async throws -> URL?) {
        self.loadBaseUrl = loadBaseUrl
    }

    convenience init(sessionStateRepository: any SessionStateRepository) {
        self.init(loadBaseUrl: {
            try await sessionStateRepository.loadCurrentSession()?
                .decodeOrgSnapshot()?
                .jsonApiBaseUrl
        })
    }

    /// Fire-and-forget entry point for tap handlers.
    func open(_ fileRef: FileRef) {
        Task { await self.resolve(fileRef) }
    }

    /// Fire-and-forget entry point for "In Dateien sichern" in a row menu.
    func save(_ fileRef: FileRef) {
        Task { await self.resolve(fileRef, intent: .save) }
    }

    /// Resolves the base URL and publishes the sheet item or an error key.
    func resolve(_ fileRef: FileRef, intent: Intent = .preview) async {
        let baseUrl: URL
        if let cachedBaseUrl {
            baseUrl = cachedBaseUrl
        } else {
            do {
                guard let loaded = try await self.loadBaseUrl() else {
                    self.errorKey = "feat.files.download.error.no_url"
                    return
                }
                baseUrl = loaded
                self.cachedBaseUrl = loaded
            } catch {
                self.errorKey = "feat.files.download.error.network"
                return
            }
        }
        self.item = Item(fileRef: fileRef, jsonApiBaseUrl: baseUrl, intent: intent)
    }
}

extension View {
    /// Attaches the preview sheet and the pre-sheet error alert driven by
    /// `resolver`. `onSheetDismiss` runs after the sheet has closed.
    func filePreviewPresentation(
        _ resolver: FilePreviewResolver,
        downloadService: FileDownloadService,
        onSheetDismiss: (() -> Void)? = nil
    ) -> some View {
        self
            .environment(\.saveFileToFiles, SaveFileToFilesAction { resolver.save($0) })
            .sheet(
                item: Binding(get: { resolver.item }, set: { resolver.item = $0 }),
                onDismiss: onSheetDismiss
            ) { item in
                FilePreviewSheet(
                    fileRef: item.fileRef,
                    jsonApiBaseUrl: item.jsonApiBaseUrl,
                    downloadService: downloadService,
                    savesOnLoad: item.intent == .save,
                    onDismiss: { resolver.item = nil }
                )
                .presentationDragIndicator(.visible)
                .presentationDetents([.large])
            }
            .alert(
                Text("feat.files.download.error.title"),
                isPresented: Binding(
                    get: { resolver.errorKey != nil },
                    set: { if $0 == false { resolver.errorKey = nil } }
                ),
                actions: {
                    Button("feat.files.download.error.dismiss", role: .cancel) {}
                },
                message: {
                    Text(LocalizedStringKey(resolver.errorKey ?? "feat.files.download.error.network"))
                }
            )
    }
}
