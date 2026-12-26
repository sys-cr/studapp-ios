//
//  CoursewareFileOpener.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Opens the files of `document`, `download`, `folder`, `audio` and `video`
//  blocks and of file links in text: metadata through `GET /file-refs/{id}`, content through the
//  existing file path and cache (`FileDownloadService`, which refetches on a
//  new `chdate` and drops the copy on 403/404). Documents open in QuickLook,
//  audio and video in the system player on the local copy, never on their
//  own. Media above 150 MB and files that may not be downloaded go to the
//  web; from 50 MB on a metered network the person is asked first.
//

import AVKit
import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// A file a block wants opened.
struct CoursewareFileRequest: Hashable {
    enum Kind: Hashable {
        case document
        case media

        init(mimeType: String) {
            let lowered = mimeType.lowercased()
            self = lowered.hasPrefix("audio/") || lowered.hasPrefix("video/") ? .media : .document
        }
    }

    let fileId: String
    let title: String
    /// `nil`: decided by the file's MIME type once its metadata is read
    /// (a link in running text names no type).
    let kind: Kind?
}

@Observable
@MainActor
final class CoursewareFileOpener {
    /// What is on screen.
    enum Presented: Identifiable {
        case document(FileRef)
        case media(FileRef)

        var id: String {
            switch self {
            case let .document(file): "d-\(file.id)"
            case let .media(file): "m-\(file.id)"
            }
        }
    }

    /// Why a file does not open in the app.
    enum Problem: Equatable {
        case needsWeb
        case tooLarge
        case failed(CoursewareFailure)
    }

    var presented: Presented?
    var problem: Problem?
    /// A large download on a metered network, waiting for a yes.
    var pendingConfirmation: (file: FileRef, kind: CoursewareFileRequest.Kind)?
    private(set) var isResolving = false

    let context: CoursewareContext
    private let dependencies: AppDependencies?
    private static let logger = Logger(subsystem: "de.studapp2.open", category: "courseware.files")

    init(context: CoursewareContext, dependencies: AppDependencies?) {
        self.context = context
        self.dependencies = dependencies
    }

    func open(_ request: CoursewareFileRequest) {
        guard self.isResolving == false, let dependencies else { return }
        self.isResolving = true
        Task {
            defer { self.isResolving = false }
            do {
                let client = try await dependencies.jsonApiClientFactory.make(forOrgId: self.context.orgId)
                let file = try await dependencies.coursewareStore.fileRef(
                    id: request.fileId, orgId: self.context.orgId, client: client
                )
                self.decide(file: file, kind: request.kind ?? CoursewareFileRequest.Kind(mimeType: file.mimeType))
            } catch is CancellationError {
                return
            } catch {
                let failure = CoursewareFailure.classify(error)
                Self.logger.notice("File metadata failed: \(String(describing: failure), privacy: .public)")
                self.problem = failure == .unavailable ? .needsWeb : .failed(failure)
            }
        }
    }

    /// Limits first, then the metered-network question, then the sheet.
    func decide(file: FileRef, kind: CoursewareFileRequest.Kind, isExpensive: Bool? = nil) {
        guard file.isDownloadable else {
            self.problem = .needsWeb
            return
        }
        if kind == .media, file.filesize > CoursewareLimits.maxMediaBytes {
            self.problem = .tooLarge
            return
        }
        let metered = isExpensive ?? CoursewareNetworkCost.shared.isExpensive
        if file.filesize >= CoursewareLimits.confirmOnCellularBytes, metered {
            self.pendingConfirmation = (file, kind)
            return
        }
        self.present(file: file, kind: kind)
    }

    func confirmPending() {
        guard let pending = self.pendingConfirmation else { return }
        self.pendingConfirmation = nil
        self.present(file: pending.file, kind: pending.kind)
    }

    private func present(file: FileRef, kind: CoursewareFileRequest.Kind) {
        self.presented = kind == .media ? .media(file) : .document(file)
    }
}

// MARK: - Presentation

extension View {
    func coursewareFilePresentation(_ opener: CoursewareFileOpener, downloads: FileDownloadService) -> some View {
        modifier(CoursewareFilePresentation(opener: opener, downloads: downloads))
    }
}

private struct CoursewareFilePresentation: ViewModifier {
    @Bindable var opener: CoursewareFileOpener
    let downloads: FileDownloadService

    func body(content: Content) -> some View {
        content
            .overlay {
                if self.opener.isResolving {
                    ProgressView()
                        .controlSize(.large)
                        .padding(Spacing.l)
                        .studAppMaterialBackground(.regular, in: RoundedRectangle(cornerRadius: Radius.card))
                        .accessibilityLabel(Text("feat.files.loading.a11y_label"))
                }
            }
            .sheet(item: self.$opener.presented) { presented in
                switch presented {
                case let .document(file):
                    FilePreviewSheet(
                        fileRef: file,
                        jsonApiBaseUrl: self.opener.context.jsonApiBaseUrl,
                        downloadService: self.downloads,
                        onDismiss: { self.opener.presented = nil }
                    )
                case let .media(file):
                    CoursewareMediaSheet(
                        file: file,
                        jsonApiBaseUrl: self.opener.context.jsonApiBaseUrl,
                        downloads: self.downloads
                    )
                }
            }
            .alert(
                "feat.courseware.file.confirm.title",
                isPresented: Binding(
                    get: { self.opener.pendingConfirmation != nil },
                    set: { if $0 == false { self.opener.pendingConfirmation = nil } }
                ),
                presenting: self.opener.pendingConfirmation
            ) { _ in
                Button("feat.courseware.file.confirm.load") { self.opener.confirmPending() }
                Button("common.cancel", role: .cancel) { self.opener.pendingConfirmation = nil }
            } message: { pending in
                let size = ByteCountFormatter.string(fromByteCount: pending.file.filesize, countStyle: .file)
                Text("feat.courseware.file.confirm.message \(size)")
            }
            .alert(
                self.problemTitle,
                isPresented: Binding(
                    get: { self.opener.problem != nil },
                    set: { if $0 == false { self.opener.problem = nil } }
                )
            ) {
                Button("common.ok", role: .cancel) { self.opener.problem = nil }
            } message: {
                Text(self.problemMessage)
            }
    }

    private var problemTitle: LocalizedStringKey {
        switch self.opener.problem {
        case .needsWeb, .tooLarge: "feat.courseware.file.web.title"
        default: "feat.courseware.file.error.title"
        }
    }

    private var problemMessage: LocalizedStringKey {
        switch self.opener.problem {
        case .needsWeb: "feat.courseware.file.web.message"
        case .tooLarge: "feat.courseware.file.too_large.message"
        case .failed(.transient): "feat.courseware.error.offline"
        case .failed(.unauthorized): "feat.courseware.error.auth"
        default: "feat.courseware.error.generic"
        }
    }
}

// MARK: - Media

/// Loads the local copy, then hands it to the system player. No autoplay.
struct CoursewareMediaSheet: View {
    let file: FileRef
    let jsonApiBaseUrl: URL
    let downloads: FileDownloadService

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                        .accessibilityLabel(Text(verbatim: self.file.name))
                } else if self.failed {
                    StudAppErrorState(
                        title: "feat.courseware.file.error.title",
                        message: "feat.courseware.error.offline",
                        retry: .init("feat.courseware.error.retry") { await self.load() }
                    )
                } else {
                    StudAppLoadingIndicator(
                        title: "feat.files.preview.loading",
                        a11yLabel: "feat.files.preview.loading.a11y_label"
                    )
                }
            }
            .navigationTitle(Text(verbatim: self.file.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { self.dismiss() }
                }
            }
        }
        .task { await self.load() }
        .onDisappear { self.player?.pause() }
    }

    private func load() async {
        self.failed = false
        do {
            let local = try await self.downloads.download(self.file, jsonApiBaseUrl: self.jsonApiBaseUrl)
            // Playback continues with the silent switch on, like any player.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            self.player = AVPlayer(url: local)
        } catch is CancellationError {
            return
        } catch {
            self.failed = true
        }
    }
}
