//
// RemoteImageLoaderTests.swift
// StudIpPlatform / Tests / Media
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Host allowlist, content checks, downsampling, caching and coalescing of
// the chat picture loader. The fetch is injected; no network.
//

import CoreGraphics
import Foundation
import ImageIO
@testable import StudIpPlatform
import UniformTypeIdentifiers
import XCTest

final class RemoteImageLoaderTests: XCTestCase {
    private let host = "studip.example.org"
    private let url = URL(string: "https://studip.example.org/assets/images/avatars/user/a_medium.png")!

    private actor Counter {
        var value = 0
        func increment() {
            self.value += 1
        }
    }

    private static func png(width: Int, height: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.3, green: 0.2, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private static func response(_ url: URL, mime: String, status: Int = 200) -> URLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": mime])!
    }

    func test_foreignHost_isRejectedWithoutFetching() async throws {
        let counter = Counter()
        let loader = RemoteImageLoader { url in
            await counter.increment()
            return (Data(), Self.response(url, mime: "image/png"))
        }
        do {
            _ = try await loader.image(
                at: XCTUnwrap(URL(string: "https://tracker.example/p.gif")),
                maxPixel: 84,
                allowedHost: self.host
            )
            XCTFail("expected rejection")
        } catch let failure as RemoteImageLoader.Failure {
            XCTAssertEqual(failure, .hostNotAllowed)
        }
        let fetches = await counter.value
        XCTAssertEqual(fetches, 0)
    }

    func test_htmlAnswer_isNotAnImage() async {
        let loader = RemoteImageLoader { url in
            (Data("<html>login</html>".utf8), Self.response(url, mime: "text/html"))
        }
        await self.assertFailure(.notAnImage, loader: loader)
    }

    func test_nonOkStatus_isATransportFailure() async throws {
        let body = try Self.png(width: 4, height: 4)
        let loader = RemoteImageLoader { url in (body, Self.response(url, mime: "image/png", status: 404)) }
        await self.assertFailure(.transport, loader: loader)
    }

    func test_oversizedAnswer_isRejected() async {
        let loader = RemoteImageLoader { url in
            (Data(count: RemoteImageLoader.maxBytes + 1), Self.response(url, mime: "image/png"))
        }
        await self.assertFailure(.tooLarge, loader: loader)
    }

    func test_image_isDownsampledToTheRequestedEdge() async throws {
        let body = try Self.png(width: 800, height: 400)
        let loader = RemoteImageLoader { url in (body, Self.response(url, mime: "image/png")) }
        let image = try await loader.image(at: self.url, maxPixel: 200, allowedHost: self.host)
        XCTAssertEqual(max(image.cgImage.width, image.cgImage.height), 200)
        XCTAssertEqual(image.cgImage.height, 100)
    }

    func test_secondRequest_comesFromTheCache_andClearEmptiesIt() async throws {
        let body = try Self.png(width: 64, height: 64)
        let counter = Counter()
        let loader = RemoteImageLoader { url in
            await counter.increment()
            return (body, Self.response(url, mime: "image/png"))
        }
        _ = try await loader.image(at: self.url, maxPixel: 32, allowedHost: self.host)
        _ = try await loader.image(at: self.url, maxPixel: 32, allowedHost: self.host)
        var fetches = await counter.value
        XCTAssertEqual(fetches, 1)
        await loader.clear()
        _ = try await loader.image(at: self.url, maxPixel: 32, allowedHost: self.host)
        fetches = await counter.value
        XCTAssertEqual(fetches, 2)
    }

    func test_cachedImage_isThereOnlyAfterLoading_andOnlyForTheAllowedHost() async throws {
        let body = try Self.png(width: 64, height: 64)
        let loader = RemoteImageLoader { url in (body, Self.response(url, mime: "image/png")) }
        XCTAssertNil(loader.cachedImage(at: self.url, maxPixel: 32, allowedHost: self.host))
        _ = try await loader.image(at: self.url, maxPixel: 32, allowedHost: self.host)
        XCTAssertNotNil(loader.cachedImage(at: self.url, maxPixel: 32, allowedHost: self.host))
        XCTAssertNil(loader.cachedImage(at: self.url, maxPixel: 32, allowedHost: "other.example.org"))
        await loader.clear()
        XCTAssertNil(loader.cachedImage(at: self.url, maxPixel: 32, allowedHost: self.host))
    }

    func test_concurrentRequests_shareOneFetch() async throws {
        let body = try Self.png(width: 64, height: 64)
        let counter = Counter()
        let loader = RemoteImageLoader { url in
            await counter.increment()
            try await Task.sleep(for: .milliseconds(50))
            return (body, Self.response(url, mime: "image/png"))
        }
        async let first = loader.image(at: self.url, maxPixel: 32, allowedHost: self.host)
        async let second = loader.image(at: self.url, maxPixel: 32, allowedHost: self.host)
        _ = try await (first, second)
        let fetches = await counter.value
        XCTAssertEqual(fetches, 1)
    }

    // MARK: - Redirects and streaming

    /// An answer that a redirect fetched from another host is refused, even
    /// though the requested URL passed the allowlist.
    func test_answerFromARedirectedForeignHost_isRejected() async throws {
        let body = try Self.png(width: 8, height: 8)
        let foreign = try XCTUnwrap(URL(string: "https://tracker.example.net/pixel.png"))
        let loader = RemoteImageLoader { _ in (body, Self.response(foreign, mime: "image/png")) }
        await self.assertFailure(.hostNotAllowed, loader: loader)
    }

    func test_redirectPolicy_staysOnTheOriginalHost() throws {
        let sameHost = try XCTUnwrap(URL(string: "https://studip.example.org/other/avatar.png"))
        let foreign = try XCTUnwrap(URL(string: "https://tracker.example.net/pixel.png"))
        let downgraded = try XCTUnwrap(URL(string: "http://studip.example.org/avatar.png"))
        XCTAssertTrue(SameHostRedirects.allows(from: self.url, to: sameHost))
        XCTAssertFalse(SameHostRedirects.allows(from: self.url, to: foreign))
        XCTAssertFalse(SameHostRedirects.allows(from: self.url, to: downgraded))
    }

    /// A body without a length header stops streaming right past the limit
    /// instead of landing in memory as a whole.
    func test_collect_stopsReadingPastTheLimit() async {
        let stream = CountingBytes(total: 10_000)
        do {
            _ = try await RemoteImageLoader.collect(stream, expectedLength: -1, limit: 100)
            XCTFail("expected tooLarge")
        } catch {
            XCTAssertEqual(error as? RemoteImageLoader.Failure, .tooLarge)
        }
        XCTAssertLessThanOrEqual(stream.consumed.value, 101)
    }

    /// An announced length above the limit fails before the first byte.
    func test_collect_rejectsAnnouncedOversize() async {
        let stream = CountingBytes(total: 10)
        do {
            _ = try await RemoteImageLoader.collect(stream, expectedLength: 5_000_000, limit: 100)
            XCTFail("expected tooLarge")
        } catch {
            XCTAssertEqual(error as? RemoteImageLoader.Failure, .tooLarge)
        }
        XCTAssertEqual(stream.consumed.value, 0)
    }

    private func assertFailure(_ expected: RemoteImageLoader.Failure, loader: RemoteImageLoader) async {
        do {
            _ = try await loader.image(at: self.url, maxPixel: 84, allowedHost: self.host)
            XCTFail("expected \(expected)")
        } catch let failure as RemoteImageLoader.Failure {
            XCTAssertEqual(failure, expected)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }
}

/// A byte stream of `total` zeros that counts how much was read.
private struct CountingBytes: AsyncSequence {
    typealias Element = UInt8

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = 0
        var value: Int {
            self.lock.withLock { self.stored }
        }

        func increment() {
            self.lock.withLock { self.stored += 1 }
        }
    }

    let total: Int
    let consumed = Counter()

    struct AsyncIterator: AsyncIteratorProtocol {
        var remaining: Int
        let consumed: Counter

        mutating func next() async -> UInt8? {
            guard self.remaining > 0 else { return nil }
            self.remaining -= 1
            self.consumed.increment()
            return 0
        }
    }

    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(remaining: self.total, consumed: self.consumed)
    }
}
