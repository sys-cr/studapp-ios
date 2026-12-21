//
//  CoursewareImageView.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pictures of `text` blocks from Stud.IP's file store: metadata through
//  `GET /file-refs/{id}`, the content through the existing file path (and
//  its per-institution cache, excluded from backup), decoded straight to
//  screen width. A picture loads only once its row is built – the lazy
//  stack builds rows as they scroll in – and at most three load at once.
//  Pictures above 10 MB, that may not be downloaded or that the app cannot
//  get or read open in the web; only an offline or signed-out request
//  shows a plain note.
//

import ImageIO
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// A decoded picture and the name VoiceOver falls back to.
nonisolated struct CoursewareLoadedImage: @unchecked Sendable {
    let cgImage: CGImage
    let fileName: String
}

/// Why a picture is not shown.
nonisolated enum CoursewareImageFailure: Error {
    /// Too large, not downloadable or not decodable: only the web shows it.
    case needsWeb
}

nonisolated protocol CoursewareImageLoading: Sendable {
    func image(fileId: String, maxPixel: Int) async throws -> CoursewareLoadedImage
}

/// At most three pictures load at the same time.
actor CoursewareImageGate {
    static let shared = CoursewareImageGate(limit: 3)

    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = limit
    }

    func run<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        await self.acquire()
        defer { self.release() }
        return try await work()
    }

    private func acquire() async {
        if self.running < self.limit {
            self.running += 1
            return
        }
        await withCheckedContinuation { self.waiting.append($0) }
    }

    private func release() {
        if self.waiting.isEmpty {
            self.running -= 1
        } else {
            self.waiting.removeFirst().resume()
        }
    }
}

nonisolated struct CoursewareImageLoader: CoursewareImageLoading {
    let context: CoursewareContext
    let store: CoursewareStore
    let factory: JsonApiClientFactory
    let downloads: FileDownloadService

    func image(fileId: String, maxPixel: Int) async throws -> CoursewareLoadedImage {
        try await CoursewareImageGate.shared.run {
            let client = try await self.factory.make(forOrgId: self.context.orgId)
            let fileRef = try await self.store.fileRef(id: fileId, orgId: self.context.orgId, client: client)
            guard fileRef.isDownloadable, fileRef.filesize <= CoursewareLimits.maxImageBytes else {
                throw CoursewareImageFailure.needsWeb
            }
            let local = try await self.downloads.download(fileRef, jsonApiBaseUrl: self.context.jsonApiBaseUrl)
            // A format ImageIO cannot read: the browser may.
            guard let image = Self.downsample(local, maxPixel: maxPixel) else { throw CoursewareImageFailure.needsWeb }
            return CoursewareLoadedImage(cgImage: image, fileName: fileRef.name)
        }
    }

    /// Decodes only as many pixels as the screen needs.
    static func downsample(_ url: URL, maxPixel: Int) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

struct CoursewareImageView: View {
    let image: CoursewareImage
    let loader: (any CoursewareImageLoading)?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.coursewareActions) private var actions
    @State private var phase: Phase = .loading

    private enum Phase {
        case loading
        case loaded(CoursewareLoadedImage)
        case needsWeb
        case failed
    }

    var body: some View {
        Group {
            switch self.phase {
            case .loading:
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .fill(StudAppColor.backgroundSecondary)
                    .frame(height: 160)
                    .overlay(ProgressView())
                    .accessibilityElement()
                    .accessibilityLabel(Text("feat.courseware.image.loading \(self.image.alt)"))
            case let .loaded(loaded):
                Image(decorative: loaded.cgImage, scale: self.displayScale)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
                    .accessibilityLabel(Text(verbatim: self.image.alt.isEmpty ? loaded.fileName : self.image.alt))
            case .needsWeb:
                CoursewareFallbackRow(
                    fallback: CoursewareFallback(reason: .needsWeb, blockType: "image"),
                    title: self.image.alt.isEmpty ? String(localized: "feat.courseware.image.title") : self.image.alt
                )
            case .failed:
                Label {
                    Text("feat.courseware.image.failed \(self.image.alt)")
                } icon: {
                    Image(systemName: "photo").accessibilityHidden(true)
                }
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
            }
        }
        .task(id: self.image.fileId) { await self.load() }
    }

    private func load() async {
        guard let loader else {
            self.phase = .failed
            return
        }
        // Screen width of the largest phone, in pixels.
        let maxPixel = Int(440 * self.displayScale)
        do {
            self.phase = try await .loaded(loader.image(fileId: self.image.fileId, maxPixel: maxPixel))
        } catch is CancellationError {
            return
        } catch CoursewareImageFailure.needsWeb {
            self.phase = .needsWeb
        } catch {
            self.phase = Self.phase(after: CoursewareFailure.classify(error))
        }
    }

    /// Offline or signed out: asking again later may help, the web would
    /// not. Everything else – withdrawn, refused, a body the server spoilt –
    /// the web page still shows.
    private static func phase(after failure: CoursewareFailure) -> Phase {
        switch failure {
        case .transient, .unauthorized: .failed
        case .unavailable, .rejected, .refused, .invalidId: .needsWeb
        }
    }
}
