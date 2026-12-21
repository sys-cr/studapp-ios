// FilePreviewSheet.swift
// App / Features / Files
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Immediate-sheet pattern for the file preview.
// ## UX flow
// Tap → the sheet opens **immediately** with the file name and
// a loading spinner → the download runs visibly inside the sheet →
// when ready: ``QuickLookPreview`` renders the PDF/image/office
// file. Hitting the Done button in QuickLook triggers the
// trampoline's `onDismiss` callback, which sets the sheet item to
// `nil` – the sheet closes automatically.
// On a download failure, the view shows an error state with a
// retry button.

import os
import StudIpCore
import StudIpUI
import SwiftUI

private let log = Logger(
    subsystem: "de.studapp2.open",
    category: "feat.files.preview_sheet"
)

/// Self-loading sheet content view for the file preview.
/// The caller only sets the sheet item – the view handles the
/// download (`task` modifier) and the render switch
/// (loading → QuickLook → error).
struct FilePreviewSheet: View {
    let fileRef: FileRef
    /// JSON:API base URL of the org (with trailing slash). Used by
    /// `FileDownloadService` to build the
    /// `/file-refs/{id}/content` route.
    let jsonApiBaseUrl: URL
    let downloadService: FileDownloadService
    /// Opens the export to the Files app as soon as the file is loaded
    /// ("In Dateien sichern" from a row menu).
    var savesOnLoad = false
    let onDismiss: () -> Void

    @State private var phase: Phase = .loading
    /// The system export sheet is up.
    @State private var isExporting = false
    /// A copy was saved in this sheet; the bar confirms it.
    @State private var isSaved = false

    private enum Phase: Equatable {
        case loading
        case ready(URL)
        case error(String)
    }

    var body: some View {
        Group {
            switch self.phase {
            case .loading:
                self.chromeWrapped { self.loadingContent }
            case let .ready(url):
                // `QuickLookPreview` ships its own `UINavigationController`
                // (Done / Share toolbar) – wrapping it in another
                // `NavigationStack` would double the chrome. Render it
                // bare; the sheet-level drag indicator + the QuickLook
                // toolbar together give the same affordance the action-menu pattern
                // sheets offer.
                VStack(spacing: 0) {
                    QuickLookPreview(
                        url: url,
                        displayName: self.fileRef.name,
                        onDismiss: self.onDismiss
                    )
                    .ignoresSafeArea(edges: .top)
                    FileSaveBar(isSaved: self.isSaved) { self.isExporting = true }
                }
                .sheet(isPresented: self.$isExporting) {
                    DocumentExportPicker(url: url) { saved in
                        self.isExporting = false
                        if saved {
                            self.isSaved = true
                            let done = String(localized: "feat.files.save_to_files.done")
                            AccessibilityNotification.Announcement(done).post()
                        }
                    }
                    .ignoresSafeArea()
                }
            case let .error(messageKey):
                self.chromeWrapped { self.errorContent(messageKey: messageKey) }
            }
        }
        .task(id: self.fileRef.id) {
            await self.loadFile()
        }
        // Handoff – the open file is advertised to nearby
        // Apple devices. Title is the filename; the content itself
        // is **not** part of the userInfo.
        .handoffActivity(
            HandoffActivity(category: .file, id: self.fileRef.id, displayTitle: self.fileRef.name),
            for: .file
        )
    }

    // MARK: - Chrome

    /// Wraps loading / error content in the action-menu pattern sheet chrome:
    /// `NavigationStack` host, inline title, Aurora-wash background
    /// and a leading "Close" toolbar button. Mirrors
    /// `StudAppFormSheet` without forcing the inner content into a
    /// `Form` / `List` (the loading/error states are simple
    /// centered VStacks).
    private func chromeWrapped(@ViewBuilder _ content: () -> some View) -> some View {
        NavigationStack {
            ZStack {
                Self.chromeBackground
                content()
            }
            .navigationTitle(Text("feat.files.preview.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { self.onDismiss() }
                }
            }
        }
    }

    /// Aurora-wash background identical to `StudAppFormSheet` so the
    /// preview sheet sits visually alongside the compose / pin-editor
    /// / widget-add sheets instead of looking like a stray system view.
    private static var chromeBackground: some View {
        ZStack(alignment: .top) {
            StudAppColor.background
            StudAppGradient.band
                .opacity(StudAppAuroraWash.sheetTop)
                .frame(height: 180)
                .blur(radius: 18)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    // MARK: - Subviews

    private var loadingContent: some View {
        VStack(spacing: Spacing.l) {
            ProgressView()
                .controlSize(.large)
                .accessibilityHidden(true)

            VStack(spacing: Spacing.xs) {
                Text(verbatim: self.fileRef.name)
                    .font(StudAppFont.body)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                Text(verbatim: self.formattedSize)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)

                Text("feat.files.preview.loading")
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .padding(.top, Spacing.xs)
            }
        }
        .padding(.horizontal, Spacing.l)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("feat.files.preview.loading.a11y_label"))
        .accessibilityValue(Text(verbatim: "\(self.fileRef.name), \(self.formattedSize)"))
    }

    private func errorContent(messageKey: String) -> some View {
        VStack(spacing: Spacing.l) {
            Image(systemName: "exclamationmark.triangle.fill")
                .studAppSymbolFont(size: 44, weight: .regular, relativeTo: .largeTitle)
                .foregroundStyle(StudAppColor.warning)
                .accessibilityHidden(true)

            Text("feat.files.preview.error.title")
                .font(StudAppFont.title3)
                .fontWeight(.semibold)

            Text(LocalizedStringKey(messageKey))
                .font(StudAppFont.body)
                .foregroundStyle(StudAppColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.l)

            Button {
                Task { await self.loadFile() }
            } label: {
                Text("feat.files.preview.error.retry")
                    .frame(minHeight: HitTarget.minimum)
                    .padding(.horizontal, Spacing.l)
            }
            .buttonStyle(.borderedProminent)
            .tint(StudAppColor.brand)
        }
        .padding(.horizontal, Spacing.l)
    }

    // MARK: - Logic

    private func loadFile() async {
        self.phase = .loading
        log.debug(
            "starting download – id=\(self.fileRef.id, privacy: .private) base=\(self.jsonApiBaseUrl.absoluteString, privacy: .private)"
        )
        do {
            let url = try await downloadService.download(
                self.fileRef,
                jsonApiBaseUrl: self.jsonApiBaseUrl
            )
            log.debug("download ok – local=\(url.lastPathComponent, privacy: .private)")
            self.phase = .ready(url)
            if self.savesOnLoad, self.isSaved == false {
                self.isExporting = true
            }
        } catch let error as FileDownloadError {
            log.error("FileDownloadError – \(String(describing: error), privacy: .private(mask: .hash))")
            phase = .error(mapDownloadError(error))
        } catch is CancellationError {
            log.debug("cancelled")
            return
        } catch {
            log.error(
                "unexpected error – \(String(describing: type(of: error)), privacy: .public): \(String(describing: error), privacy: .private)"
            )
            self.phase = .error("feat.files.download.error.network")
        }
    }

    private func mapDownloadError(_ error: FileDownloadError) -> String {
        switch error {
        case .notDownloadable: "feat.files.download.error.forbidden"
        case .noDownloadUrl: "feat.files.download.error.no_url"
        case let .httpError(status): Self.localizationKeyForHTTPError(status: status)
        case .transport: "feat.files.download.error.network"
        case .localStorage: "feat.files.download.error.storage"
        case .notAuthenticated: "feat.files.download.error.auth"
        case .serverOutput: "feat.files.download.error.server"
        }
    }

    /// Differentiates so the UI doesn't tell users "try again" for a
    /// server-side bug that needs a Stud.IP admin's attention. 5xx
    /// surfaces a clearer "server-side problem" copy; 403/404 surface
    /// as "file not available".
    private static func localizationKeyForHTTPError(status: Int) -> String {
        switch status {
        case 401: "feat.files.download.error.auth"
        case 403, 404: "feat.files.download.error.forbidden"
        case 500 ..< 600: "feat.files.download.error.server"
        default: "feat.files.download.error.network"
        }
    }

    private var formattedSize: String {
        ByteCountFormatter.string(
            fromByteCount: self.fileRef.filesize,
            countStyle: .file
        )
    }
}
