//
//  CoursewareRichTextView.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Courseware text with its pictures in place. Pictures of `text` blocks
//  come from Stud.IP's file store: metadata through `GET /file-refs/{id}`,
//  the content through the existing file path (and its per-institution
//  cache, excluded from backup), decoded straight to screen width. The web
//  view only allows `data:` images, so each loaded picture is handed to it
//  as a data address in place of its placeholder. Pictures load once the
//  row is built – the lazy stack builds rows as they scroll in – and at
//  most three load at once. A picture above 10 MB, one that may not be
//  downloaded or one that fails keeps its placeholder. Links to files of
//  the instance carry their file-type icon and open in the app
//  (`CoursewareFileLinkIcons`).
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
    /// Too large or not downloadable: only the web shows it.
    case needsWeb
    case failed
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
            guard let image = Self.downsample(local, maxPixel: maxPixel) else { throw CoursewareImageFailure.failed }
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

/// A run of Courseware text; its pictures fill in as they load.
struct CoursewareRichTextView: View {
    let text: CoursewareRichText
    let loader: (any CoursewareImageLoading)?

    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.coursewareActions) private var actions
    @Environment(\.coursewareTextSettling) private var settling
    @State private var pictures: [String: CoursewareImageData.Picture] = [:]
    /// The HTML with its formulas typeset; the text shows once it is there,
    /// so it does not jump.
    @State private var typeset: CoursewareFormulaTypesetter.Typeset?
    /// Ticket of the page settling while this text waits for its height.
    @State private var settlingTicket: UUID?

    var body: some View {
        // A container that is there from the start, for the tasks below.
        VStack(spacing: 0) {
            if CoursewareFormula.mayOccur(in: self.text.html) == false {
                self.web(self.text.html)
            } else if let typeset {
                self.web(typeset.html, styleSheet: typeset.styleSheet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: self.text.html) {
            guard CoursewareFormula.mayOccur(in: self.text.html) else { return }
            self.typeset = await CoursewareFormulaTypesetter.shared.typeset(self.text.html)
        }
        .task(id: self.text.images) { await self.load() }
        .onAppear { self.settlingTicket = self.settling?.begin() }
        .onDisappear { self.endSettling() }
    }

    private func web(_ html: String, styleSheet: String = "") -> some View {
        SafeHtmlBodyView(
            html: CoursewareFileLinkIcons.filled(
                CoursewareImageData.filled(html, images: self.text.images, pictures: self.pictures),
                colorScheme: self.colorScheme,
                scale: self.displayScale
            ),
            styleSheet: styleSheet,
            linkHandler: { url in
                // Files of the instance open in the app, like a download block's.
                guard let request = CoursewareFileLinkIcons.request(for: url) else { return false }
                self.actions.openFile(request)
                return true
            },
            onLoaded: { self.endSettling() }
        )
    }

    private func endSettling() {
        guard let ticket = self.settlingTicket else { return }
        self.settlingTicket = nil
        self.settling?.end(ticket)
    }

    /// Loads every picture, then hands them to the web view in one go:
    /// each reload of the web view measures its height anew.
    private func load() async {
        guard let loader, self.text.images.isEmpty == false else { return }
        // Screen width of the largest phone, in pixels.
        let maxPixel = Int(440 * self.displayScale)
        let loaded = await withTaskGroup(of: (String, CoursewareImageData.Picture?).self) { group in
            for image in self.text.images {
                group.addTask {
                    let picture = try? await loader.image(fileId: image.fileId, maxPixel: maxPixel)
                    return (image.fileId, picture.flatMap(CoursewareImageData.Picture.init))
                }
            }
            var result: [String: CoursewareImageData.Picture] = [:]
            for await (fileId, picture) in group {
                result[fileId] = picture
            }
            return result
        }
        guard Task.isCancelled == false, loaded.isEmpty == false else { return }
        self.pictures = loaded
    }
}

/// Puts loaded pictures into the HTML of a Courseware text.
nonisolated enum CoursewareImageData {
    /// JPEG quality of pictures without transparency.
    static let jpegQuality = 0.82

    /// A loaded picture as the HTML needs it.
    struct Picture: Equatable {
        let address: String
        let fileName: String

        init(address: String, fileName: String) {
            self.address = address
            self.fileName = fileName
        }

        init?(_ image: CoursewareLoadedImage) {
            guard let address = CoursewareImageData.dataAddress(of: image.cgImage) else { return nil }
            self.init(address: address, fileName: image.fileName)
        }
    }

    /// `html` with each loaded picture's placeholder replaced by its data
    /// address. A picture without a description is read out by its file name.
    static func filled(_ html: String, images: [CoursewareImage], pictures: [String: Picture]) -> String {
        var html = html
        for image in images {
            guard let picture = pictures[image.fileId] else { continue }
            html = html
                .components(separatedBy: "<img")
                .map { Self.filled($0, source: image.placeholderSource, with: picture) }
                .joined(separator: "<img")
        }
        return html
    }

    /// The text from one `<img` to the next, which starts with that tag.
    private static func filled(_ part: String, source: String, with picture: Picture) -> String {
        guard let close = part.firstIndex(of: ">"), part[..<close].contains(source) else { return part }
        let name = CoursewareImage.attributeValue(picture.fileName)
        var tag = part[..<close].replacingOccurrences(of: "alt=\"\"", with: "alt=\"\(name)\"")
        if tag.contains("alt=\"") == false { tag = " alt=\"\(name)\"" + tag }
        return tag.replacingOccurrences(of: "src=\"\(source)\"", with: "src=\"\(picture.address)\"") + part[close...]
    }

    /// A `data:` address of the picture: PNG when it has transparency, JPEG otherwise.
    static func dataAddress(of image: CGImage) -> String? {
        let hasAlpha = switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
        let type = hasAlpha ? "public.png" : "public.jpeg"
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return nil }
        let options = hasAlpha ? nil : [kCGImageDestinationLossyCompressionQuality: Self.jpegQuality] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        let mime = hasAlpha ? "image/png" : "image/jpeg"
        return "data:\(mime);base64,\((data as Data).base64EncodedString())"
    }
}
