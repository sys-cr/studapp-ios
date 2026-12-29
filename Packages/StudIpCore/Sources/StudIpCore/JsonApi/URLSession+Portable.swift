//
// URLSession+Portable.swift
// StudIpCore / JsonApi
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Async transfer calls that also compile against the Linux Foundation used
// by CI, which lacks the async `URLSession` API. Apple platforms forward
// straight to the system implementation.
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

extension URLSession {
    /// `data(for:)` on every platform.
    func loadData(for request: URLRequest) async throws -> (Data, URLResponse) {
        #if canImport(FoundationNetworking)
            let answer: (Data, URLResponse) = try await withCheckedThrowingContinuation { continuation in
                let task = self.dataTask(with: request) { data, response, error in
                    if let data, let response {
                        continuation.resume(returning: (data, response))
                    } else {
                        continuation.resume(throwing: error ?? URLError(.badServerResponse))
                    }
                }
                task.resume()
            }
            // The system API throws after a cancellation, so this does too.
            try Task.checkCancellation()
            return answer
        #else
            return try await self.data(for: request)
        #endif
    }

    /// `data(for:)` that gives up once the body grows beyond `limit` bytes,
    /// so a hostile server cannot fill the memory. Linux Foundation has no
    /// streaming API; there the body is checked after loading.
    func loadData(for request: URLRequest, limit: Int) async throws -> (Data, URLResponse) {
        #if canImport(FoundationNetworking)
            let (data, response) = try await self.loadData(for: request)
            guard response.expectedContentLength <= Int64(limit), data.count <= limit else { throw ResponseTooLarge() }
            return (data, response)
        #else
            let (bytes, response) = try await self.bytes(for: request)
            guard response.expectedContentLength <= Int64(limit) else { throw ResponseTooLarge() }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                guard data.count <= limit else { throw ResponseTooLarge() }
            }
            return (data, response)
        #endif
    }

    /// `download(for:)` on every platform. The returned file is owned by the
    /// caller, as with the system API. Linux Foundation's download tasks do
    /// not hand custom URL protocols a file, so there the body is loaded and
    /// written to a temporary file.
    func downloadFile(for request: URLRequest) async throws -> (URL, URLResponse) {
        #if canImport(FoundationNetworking)
            let (data, response) = try await self.loadData(for: request)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try data.write(to: file)
            return (file, response)
        #else
            try await self.download(for: request)
        #endif
    }
}

/// A response body above the limit a caller set.
struct ResponseTooLarge: Error {}
