//
// RemoteImageLoader.swift
// StudIpPlatform / Media
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Loads small pictures (avatars, course pictures, inline images). Only hosts
// the caller allows are contacted – redirects included –, the answer must
// be an image of bounded size (a larger body is cut off while it streams,
// not after it sits in memory), it is decoded straight to the display
// size, and the decoded bitmaps live in a memory cache with a byte cap –
// never on disk.
//

import CoreGraphics
import Foundation
import ImageIO
import StudIpCore

/// A decoded bitmap, safe to hand across actors.
public final class LoadedImage: @unchecked Sendable {
    /// The downsampled image.
    public let cgImage: CGImage

    init(_ cgImage: CGImage) {
        self.cgImage = cgImage
    }

    /// Approximate memory footprint used as cache cost.
    var byteCount: Int {
        self.cgImage.bytesPerRow * self.cgImage.height
    }
}

/// Fetches, validates, downsamples and caches remote pictures.
public actor RemoteImageLoader {
    /// Why nothing came back.
    public enum Failure: Error, Equatable {
        case hostNotAllowed
        case notAnImage
        case tooLarge
        case undecodable
        case transport
    }

    /// Largest response accepted.
    public static let maxBytes = 4 * 1_024 * 1_024

    public typealias Fetch = @Sendable (URL) async throws -> (Data, URLResponse)

    private let fetch: Fetch
    /// `NSCache` is thread-safe, so ``cachedImage(at:maxPixel:allowedHost:)``
    /// may read it outside the actor.
    private nonisolated(unsafe) let cache = NSCache<NSString, LoadedImage>()
    private var inFlight: [String: Task<LoadedImage, Error>] = [:]

    /// Creates the loader. The default fetch uses an ephemeral session:
    /// no cookies, no credentials, no URL cache; it follows a redirect only
    /// to the host of the original URL and stops reading at ``maxBytes``.
    public init(cacheByteLimit: Int = 24 * 1_024 * 1_024, fetch: Fetch? = nil) {
        self.cache.totalCostLimit = cacheByteLimit
        self.cache.countLimit = 400
        if let fetch {
            self.fetch = fetch
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.timeoutIntervalForRequest = 15
            let session = URLSession(configuration: configuration)
            self.fetch = { url in try await Self.boundedFetch(url, session: session) }
        }
    }

    /// Streams the body and gives up as soon as it outgrows ``maxBytes`` – a
    /// huge answer never lands in memory as a whole. Redirects stay on the
    /// original host (``SameHostRedirects``).
    static func boundedFetch(_ url: URL, session: URLSession) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(from: url, delegate: SameHostRedirects())
        let data = try await Self.collect(bytes, expectedLength: response.expectedContentLength, limit: Self.maxBytes)
        return (data, response)
    }

    /// Reads `bytes` up to `limit`; throws ``Failure/tooLarge`` as soon as the
    /// announced length or the bytes read so far exceed it.
    static func collect<Bytes: AsyncSequence>(
        _ bytes: Bytes,
        expectedLength: Int64,
        limit: Int
    ) async throws -> Data where Bytes.Element == UInt8 {
        guard expectedLength <= Int64(limit) else { throw Failure.tooLarge }
        var data = Data()
        if expectedLength > 0 { data.reserveCapacity(Int(expectedLength)) }
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.tooLarge }
            data.append(byte)
        }
        return data
    }

    /// The image at `url`, decoded so its longest edge is at most `maxPixel`.
    public func image(at url: URL, maxPixel: Int, allowedHost: String) async throws -> LoadedImage {
        guard BlubberMediaPolicy.isLoadable(url, allowedHost: allowedHost) else { throw Failure.hostNotAllowed }
        let key = Self.cacheKey(url, maxPixel: maxPixel)
        if let cached = self.cache.object(forKey: key as NSString) { return cached }
        if let running = self.inFlight[key] { return try await running.value }
        let fetch = self.fetch
        let task = Task<LoadedImage, Error> {
            try await Self.load(url, maxPixel: maxPixel, allowedHost: allowedHost, fetch: fetch)
        }
        self.inFlight[key] = task
        defer { self.inFlight[key] = nil }
        let image = try await task.value
        self.cache.setObject(image, forKey: key as NSString, cost: image.byteCount)
        return image
    }

    /// The image if it is already in memory, without waiting: a row that
    /// scrolls back in shows its picture at once.
    public nonisolated func cachedImage(at url: URL, maxPixel: Int, allowedHost: String) -> LoadedImage? {
        guard BlubberMediaPolicy.isLoadable(url, allowedHost: allowedHost) else { return nil }
        return self.cache.object(forKey: Self.cacheKey(url, maxPixel: maxPixel) as NSString)
    }

    private static func cacheKey(_ url: URL, maxPixel: Int) -> String {
        "\(maxPixel)|\(url.absoluteString)"
    }

    /// Drops every cached bitmap (logout, widget removed).
    public func clear() {
        self.cache.removeAllObjects()
    }

    private static func load(_ url: URL, maxPixel: Int, allowedHost: String, fetch: Fetch) async throws -> LoadedImage {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await fetch(url)
        } catch Failure.tooLarge {
            throw Failure.tooLarge
        } catch {
            throw Failure.transport
        }
        // The answer may come from wherever a redirect led; it has to pass
        // the same host check as the URL that was asked for.
        if let final = response.url, BlubberMediaPolicy.isLoadable(final, allowedHost: allowedHost) == false {
            throw Failure.hostNotAllowed
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Failure.transport }
        guard response.mimeType?.lowercased().hasPrefix("image/") == true else { throw Failure.notAnImage }
        guard data.count <= Self.maxBytes else { throw Failure.tooLarge }
        guard let image = Self.downsample(data, maxPixel: maxPixel) else { throw Failure.undecodable }
        return LoadedImage(image)
    }

    /// Decodes only as many pixels as the display needs.
    static func downsample(_ data: Data, maxPixel: Int) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

/// Follows a redirect only when it stays on the host of the original
/// request (which already passed the allowlist). Anything else ends the
/// load with the 3xx, which fails the status check.
final class SameHostRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(Self.allows(from: task.originalRequest?.url, to: request.url) ? request : nil)
    }

    static func allows(from original: URL?, to target: URL?) -> Bool {
        guard let host = original?.host, let target else { return false }
        return BlubberMediaPolicy.isLoadable(target, allowedHost: host)
    }
}
