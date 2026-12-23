//
//  FolderTreeView.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  List view for a folder position (course root or subfolder).
//
//  Constraints:
//    – Hit targets ≥ 44 pt, VoiceOver
//    – Works on 375 pt
//    – All strings via Localizable.xcstrings
//    – Status never by color alone (lock icon when not readable,
//      cloud-down icon when download pending)
//

import StudIpCore
import StudIpUI
import SwiftUI
import UniformTypeIdentifiers

struct FolderTreeView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var viewModel: FolderTreeViewModel

    /// Invoked when the user taps a subfolder.
    let onSelectFolder: (Folder) -> Void

    /// Invoked when the user taps a FileRef – the caller
    /// (``FilesRootView``) starts the download and opens the
    /// QuickLook sheet.
    let onSelectFileRef: (FileRef) -> Void

    /// Optional pull-to-refresh handler.
    let onRefresh: @Sendable () async -> Void

    /// Verbatim title shown in the unified nav bar – course title for
    /// the course root, subfolder name when drilled down. Set by
    /// ``FolderTreeScreen`` (the routing wrapper).
    let navigationTitle: String

    @State private var showingDocumentPicker = false
    @State private var showingScanner = false
    /// A scan whose upload failed. Its file is the user's only copy, so it
    /// stays until they retry, share or discard it.
    @State private var unsentScan: UnsentScan?
    @State private var sharingScan: UnsentScan?

    struct UnsentScan: Identifiable, Equatable {
        let url: URL
        let mimeType: String
        var id: URL {
            self.url
        }
    }

    var body: some View {
        StudAppContent(
            verbatimTitle: self.navigationTitle,
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.files.folder.back.title",
                    a11yLabel: "feat.files.folder.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            trailing: {
                // Scan + Upload live in the header action menu.
                // The upload entry is shown only on writable folders. Scan stays available
                // everywhere – on-device VisionKit, no server
                // write involved.
                if self.viewModel.currentFolder != nil {
                    StudAppHeaderActionMenu {
                        if let folder = self.viewModel.currentFolder,
                           folder.isWritable {
                            Button {
                                self.showingDocumentPicker = true
                            } label: {
                                Label(
                                    "feat.files.upload.fab.a11y_label",
                                    systemImage: "plus.circle"
                                )
                            }
                            .disabled(self.viewModel.uploadInProgress)
                        }
                        Button {
                            self.showingScanner = true
                        } label: {
                            Label(
                                "navbar.action_menu.scan_document",
                                systemImage: "doc.viewfinder"
                            )
                        }
                    }
                }
            }
        ) {
            switch self.viewModel.viewState {
            case .loading:
                StudAppLoadingIndicator(
                    title: "feat.files.loading.message",
                    a11yLabel: "feat.files.loading.a11y_label"
                )
            case let .loaded(folders, fileRefs):
                if folders.isEmpty, fileRefs.isEmpty {
                    self.emptyView
                } else {
                    self.cardLayout(folders: folders, fileRefs: fileRefs)
                }
            case let .error(message):
                StudAppErrorState(
                    title: "feat.files.error.title",
                    message: LocalizedStringResource(String.LocalizationValue(message)),
                    retry: .init("feat.files.error.retry") {
                        await self.onRefresh()
                    }
                )
            }
        }
        .refreshable { await self.onRefresh() }
        .task { await self.viewModel.load() }
        // Upload + Scan moved from a FAB stack into the trailing
        // slot of the header (the action-menu pattern action menu – see the
        // `trailing:` block above on `StudAppContent`). Sheets
        // for the file picker and the document scanner stay here
        // since they are wired off the same `@State` flags the
        // menu entries set.
        .sheet(isPresented: self.$showingDocumentPicker) {
            UploadDocumentPicker { fileURL, mimeType in
                self.showingDocumentPicker = false
                Task { await self.viewModel.upload(fileURL: fileURL, mimeType: mimeType) }
            }
            .ignoresSafeArea()
        }
        // Scanner: OCR + PDF on-device. In a writable folder the
        // finished file goes through the same direct upload as the
        // document picker.
        .sheet(isPresented: self.$showingScanner) {
            DocumentScannerSheet(
                onDismiss: { self.showingScanner = false },
                onUpload: self.scanUploadHandler
            )
        }
        .alert(
            Text("feat.files.upload.error.title"),
            isPresented: Binding(
                get: { self.viewModel.uploadErrorKey != nil },
                set: { if $0 == false { self.viewModel.uploadErrorKey = nil } }
            ),
            actions: {
                if let scan = self.unsentScan {
                    Button("feat.files.scan.upload_failed.retry") { self.uploadScan(scan) }
                    Button("feat.files.scan.upload_failed.share") { self.sharingScan = scan }
                    Button("feat.files.scan.upload_failed.discard", role: .destructive) { self.discard(scan) }
                } else {
                    Button("feat.files.upload.error.dismiss", role: .cancel) {}
                }
            },
            message: {
                Text(LocalizedStringKey(self.viewModel.uploadErrorKey ?? "feat.files.upload.error.network"))
            }
        )
        .sheet(
            item: self.$sharingScan,
            onDismiss: { self.unsentScan.map(self.discard) },
            content: { scan in FileShareSheet(url: scan.url, utType: UTType(mimeType: scan.mimeType) ?? .data) }
        )
    }

    private func uploadScan(_ scan: UnsentScan) {
        // Set before the upload so the error alert already offers the
        // scan's actions when it appears.
        self.unsentScan = scan
        Task {
            if await self.viewModel.uploadScan(fileURL: scan.url, mimeType: scan.mimeType) {
                self.unsentScan = nil
            }
        }
    }

    private func discard(_ scan: UnsentScan) {
        try? FileManager.default.removeItem(at: scan.url)
        self.unsentScan = nil
    }

    /// Upload hook for the scanner; `nil` when the folder is not writable.
    private var scanUploadHandler: ((URL, String) -> Void)? {
        guard self.viewModel.currentFolder?.isWritable == true else { return nil }
        return { fileURL, mimeType in
            self.uploadScan(UnsentScan(url: fileURL, mimeType: mimeType))
        }
    }

    // MARK: - Subviews

    private var emptyView: some View {
        StudAppEmptyState(
            systemImage: "folder.badge.questionmark",
            title: "feat.files.empty.title",
            description: "feat.files.empty.description"
        )
    }

    /// Card-style layout matching the unified push-detail pattern –
    /// section header, liquid-glass cards per row, no `List` chrome.
    /// `StudAppContent` already wraps this in a ScrollView + VStack
    /// with `Spacing.l` between children, so we only emit the sections
    /// in order here.
    @ViewBuilder
    private func cardLayout(folders: [Folder], fileRefs: [FileRef]) -> some View {
        if folders.isEmpty == false {
            self.foldersSection(folders)
        }
        if fileRefs.isEmpty == false {
            self.filesSection(fileRefs)
        }
    }

    private func foldersSection(_ folders: [Folder]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            self.sectionHeader("feat.files.section.folders")
            ForEach(folders) { folder in
                Button {
                    self.onSelectFolder(folder)
                } label: {
                    FolderRow(folder: folder)
                        .padding(.horizontal, Spacing.m)
                        .padding(.vertical, Spacing.s + 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .background(Self.cardBackground)
                }
                .buttonStyle(.plain)
                .disabled(folder.isReadable == false)
            }
        }
    }

    private func filesSection(_ fileRefs: [FileRef]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            self.sectionHeader("feat.files.section.files")
            ForEach(fileRefs) { fileRef in
                // Every entry point funnels file taps through
                // `FilePreviewResolver`; here we only propagate.
                Button {
                    self.onSelectFileRef(fileRef)
                } label: {
                    FileRefRow(fileRef: fileRef)
                        .padding(.horizontal, Spacing.m)
                        .padding(.vertical, Spacing.s + 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .background(Self.cardBackground)
                }
                .buttonStyle(.plain)
                .disabled(fileRef.isDownloadable == false)
                .fileSaveContextMenu(fileRef)
            }
        }
    }

    private func sectionHeader(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(StudAppFont.subheadline.weight(.semibold))
            .foregroundStyle(StudAppColor.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Shared card chrome – `.ultraThinMaterial` fill + hairline
    /// secondary border + low shadow. Matches the file cards in
    /// `AllFilesByCourseView` so both file surfaces read as one
    /// family.
    private static var cardBackground: some View {
        ZStack {
            Color.clear
                .studAppMaterialBackground(
                    .ultraThin,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Rows

private struct FolderRow: View {
    let folder: Folder

    var body: some View {
        HStack(spacing: Spacing.m) {
            // Readable folders get the brand-tinted tile (same
            // chrome as widget headers + tool placeholders) so the
            // lila glyph stays high-contrast on the dark-mode
            // surface. Locked folders show the lock-badge variant
            // without a tile because the secondary tint already
            // signals "muted" – a tile around a muted glyph reads
            // as "this is interactive" which would be misleading.
            if self.folder.isReadable {
                StudAppIconTile(.systemImage("folder.fill"))
            } else {
                Image(systemName: "folder.fill.badge.minus")
                    .imageScale(.large)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .frame(width: 32)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 2) {
                // `Folder.displayName` runs the same `EventTitleCleaner`
                // that `Course.displayTitle` uses, so root folders
                // named "Vorlesung: ANSS26.174 American Studies II"
                // render without the institution-internal code.
                Text(verbatim: self.folder.displayName)
                    .font(StudAppFont.body)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if !self.folder.isReadable {
                    Text("feat.files.folder.locked")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }

            Spacer(minLength: 0)

            if self.folder.isReadable {
                Image(systemName: "chevron.right")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: HitTarget.minimum)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.folder.displayName))
        .accessibilityHint(self.folder.isReadable
            ? Text("feat.files.folder.a11y_hint")
            : Text("feat.files.folder.locked.a11y_hint"))
        .accessibilityAddTraits(self.folder.isReadable ? .isButton : [])
    }
}

private struct FileRefRow: View {
    let fileRef: FileRef

    var body: some View {
        HStack(spacing: Spacing.m) {
            // Unified MIME icon via StudAppFileTypeIcon. PDF is red
            // everywhere like in iOS Files/Mail; the lock icon on
            // the right signals the non-downloadable state.
            StudAppFileTypeIcon(mimeType: self.fileRef.mimeType, style: .listRow)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: self.fileRef.name)
                    .font(StudAppFont.body)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(verbatim: self.formattedSize(self.fileRef.filesize))
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }

            Spacer(minLength: 0)

            if !self.fileRef.isDownloadable {
                // Status never by color alone – lock icon + label.
                Image(systemName: "lock.fill")
                    .imageScale(.small)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "arrow.down.circle")
                    .studAppSymbolFont(size: 18, weight: .regular, relativeTo: .body)
                    .foregroundStyle(StudAppColor.brand)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: HitTarget.minimum)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.fileRef.name))
        .accessibilityValue(Text(verbatim: self.formattedSize(self.fileRef.filesize)))
        .accessibilityHint(self.fileRef.isDownloadable
            ? Text("feat.files.file.a11y_hint")
            : Text("feat.files.file.locked.a11y_hint"))
        .accessibilityAddTraits(self.fileRef.isDownloadable ? .isButton : [])
    }

    // File-type icons come from `StudAppFileTypeIcon` in StudIpUI.

    private func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(
            fromByteCount: bytes,
            countStyle: .file
        )
    }
}
