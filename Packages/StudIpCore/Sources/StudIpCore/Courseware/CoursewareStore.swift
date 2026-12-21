//
//  CoursewareStore.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Session memory of the Courseware reader – never written to disk.
//
//  | Content          | Freshness                          | Outdated state            |
//  |------------------|------------------------------------|---------------------------|
//  | Units per course | 15 min                             | offline / 5xx / rejected  |
//  | Tree per unit    | every open, `If-None-Match` → 304  | same                      |
//  | Page content     | every open; LRU of 30 per institution | same, marked "outdated" |
//
//  401 (also a login page instead of JSON), 403 and 404 never return the
//  old state; 403 and 404 remove the entry. Everything is dropped when the
//  session epoch advances (sign-out) and on ``clear()``.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// A value and whether it is the session's older copy because the instance
/// could not be asked.
public struct CoursewareLoaded<Value: Sendable>: Sendable {
    public let value: Value
    /// `true`: shown with the note "outdated".
    public let isStale: Bool

    public init(value: Value, isStale: Bool) {
        self.value = value
        self.isStale = isStale
    }
}

/// Why a Courseware request failed, as far as the reader cares.
public enum CoursewareFailure: Error, Equatable, Sendable {
    /// Offline, timeout, `5xx`, `429` – asking again may help.
    case transient
    /// The answer was not usable (too large, not JSON:API).
    case rejected
    /// `401` after the refresh, a failed refresh or a login page.
    case unauthorized
    /// `403` or `404`: the page is not (or no longer) available.
    case unavailable
    /// An id broke the id rules; nothing was requested.
    case invalidId
    /// Anything else the instance refused.
    case refused

    /// Classifies any error a request threw.
    public static func classify(_ error: any Error) -> CoursewareFailure {
        if let failure = error as? CoursewareFailure { return failure }
        if let download = error as? FileDownloadError { return self.classify(download) }
        guard let apiError = error as? JsonApiError else {
            // The token refresh failed; the session handling takes over.
            return .unauthorized
        }
        return self.classify(apiError)
    }

    private static func classify(_ apiError: JsonApiError) -> CoursewareFailure {
        switch apiError.status {
        case 401: .unauthorized
        case 403, 404, 410: .unavailable
        case 429, 500 ..< 600: .transient
        case -1: self.classifyLocal(apiError.code)
        default: .refused
        }
    }

    /// The content of a file a block shows (pictures, media).
    static func classify(_ error: FileDownloadError) -> CoursewareFailure {
        switch error {
        case .notDownloadable, .noDownloadUrl: .unavailable
        case let .httpError(status): self.classify(JsonApiError(status: status))
        case .transport: .transient
        case .notAuthenticated: .unauthorized
        case .serverOutput: .rejected
        case .localStorage: .refused
        }
    }

    private static func classifyLocal(_ code: String?) -> CoursewareFailure {
        switch code {
        case "decode", "too_large": .rejected
        case "invalid_id", "url_build": .invalidId
        default: .transient
        }
    }

    /// Whether the session's older copy may stand in.
    public var servesStaleCopy: Bool {
        self == .transient || self == .rejected
    }
}

/// In-memory caches of units, trees and pages, per institution.
public actor CoursewareStore {
    private struct UnitsEntry {
        let units: [CoursewareUnit]
        let fetchedAt: Date
    }

    private struct TreeEntry {
        let tree: CoursewareTree
        let etag: String?
    }

    private struct FileRefEntry {
        let fileRef: FileRef
        let fetchedAt: Date
    }

    /// How long file metadata is reused while a page is read.
    static let fileRefLifetime: TimeInterval = 5 * 60

    private let epoch: SessionEpoch
    private let now: @Sendable () -> Date
    private var token: SessionEpoch.Token
    private var units: [String: [String: UnitsEntry]] = [:]
    private var trees: [String: [String: TreeEntry]] = [:]
    private var pages: [String: [String: CoursewarePage]] = [:]
    private var pageOrder: [String: [String]] = [:]
    private var fileRefs: [String: [String: FileRefEntry]] = [:]

    #if canImport(OSLog)
        private let logger = Logger(subsystem: "de.studapp2.open", category: "courseware")
    #endif

    public init(epoch: SessionEpoch = .shared, now: @Sendable @escaping () -> Date = { Date() }) {
        self.epoch = epoch
        self.now = now
        self.token = epoch.current
    }

    /// Drops everything (sign-out, delete all local data).
    public func clear() {
        self.units = [:]
        self.trees = [:]
        self.pages = [:]
        self.pageOrder = [:]
        self.fileRefs = [:]
        self.token = self.epoch.current
    }

    /// A sign-out since the last call empties the memory.
    private func checkEpoch() {
        guard self.epoch.isCurrent(self.token) == false else { return }
        self.clear()
    }

    // MARK: - Units

    /// Units of a course; reused for 15 minutes unless `forceRefresh`.
    public func units(
        courseId: String,
        orgId: String,
        client: JsonApiClient,
        forceRefresh: Bool = false
    ) async throws -> CoursewareLoaded<[CoursewareUnit]> {
        self.checkEpoch()
        let cached = self.units[orgId]?[courseId]
        if let cached, forceRefresh == false,
           self.now().timeIntervalSince(cached.fetchedAt) < CoursewareLimits.unitListLifetime {
            return CoursewareLoaded(value: cached.units, isStale: false)
        }
        let token = self.epoch.current
        do {
            let fresh = try await client.coursewareUnits(courseId: courseId)
            guard self.epoch.isCurrent(token) else { throw CancellationError() }
            self.units[orgId, default: [:]][courseId] = UnitsEntry(units: fresh, fetchedAt: self.now())
            return CoursewareLoaded(value: fresh, isStale: false)
        } catch {
            return try self.recover(error, cached: cached?.units) {
                self.units[orgId]?[courseId] = nil
            }
        }
    }

    // MARK: - Tree

    /// The page tree of a unit, asked conditionally.
    public func tree(
        unit: CoursewareUnit,
        orgId: String,
        client: JsonApiClient
    ) async throws -> CoursewareLoaded<CoursewareTree> {
        self.checkEpoch()
        let cached = self.trees[orgId]?[unit.id]
        let token = self.epoch.current
        do {
            let answer = try await client.coursewareDescendants(rootId: unit.rootElementId, etag: cached?.etag)
            guard self.epoch.isCurrent(token) else { throw CancellationError() }
            switch answer {
            case .notModified:
                if let cached { return CoursewareLoaded(value: cached.tree, isStale: false) }
                // A 304 without a copy cannot happen (no validator was sent).
                throw CoursewareFailure.rejected
            case let .fresh(nodes, isTruncated, etag):
                let tree = CoursewareTree(root: Self.rootNode(of: unit), descendants: nodes, isTruncated: isTruncated)
                self.trees[orgId, default: [:]][unit.id] = TreeEntry(tree: tree, etag: etag)
                return CoursewareLoaded(value: tree, isStale: false)
            }
        } catch {
            return try self.recover(error, cached: cached?.tree) {
                self.trees[orgId]?[unit.id] = nil
            }
        }
    }

    static func rootNode(of unit: CoursewareUnit) -> CoursewareNode {
        CoursewareNode(
            id: unit.rootElementId,
            parentId: nil,
            title: unit.title,
            position: 0,
            canVisit: unit.rootCanVisit
        )
    }

    // MARK: - Pages

    /// A page, always asked anew; the copy of this session stands in when the
    /// instance cannot be asked.
    public func page(
        id: String,
        orgId: String,
        client: JsonApiClient
    ) async throws -> CoursewareLoaded<CoursewarePage> {
        self.checkEpoch()
        let cached = self.pages[orgId]?[id]
        let token = self.epoch.current
        do {
            let fresh = try await client.coursewarePage(id: id)
            guard self.epoch.isCurrent(token) else { throw CancellationError() }
            self.remember(fresh, orgId: orgId)
            return CoursewareLoaded(value: fresh, isStale: false)
        } catch {
            return try self.recover(error, cached: cached) {
                self.forgetPage(id: id, orgId: orgId)
            }
        }
    }

    /// The copy of this session, if any.
    public func cachedPage(id: String, orgId: String) -> CoursewarePage? {
        self.checkEpoch()
        return self.pages[orgId]?[id]
    }

    private func remember(_ page: CoursewarePage, orgId: String) {
        self.pages[orgId, default: [:]][page.id] = page
        var order = (self.pageOrder[orgId] ?? []).filter { $0 != page.id }
        order.append(page.id)
        while order.count > CoursewareLimits.maxCachedPages {
            let evicted = order.removeFirst()
            self.pages[orgId]?[evicted] = nil
        }
        self.pageOrder[orgId] = order
    }

    private func forgetPage(id: String, orgId: String) {
        self.pages[orgId]?[id] = nil
        self.pageOrder[orgId]?.removeAll { $0 == id }
    }

    // MARK: - Files

    /// Metadata of a file a block points at; reused for five minutes.
    public func fileRef(id: String, orgId: String, client: JsonApiClient) async throws -> FileRef {
        self.checkEpoch()
        if let cached = self.fileRefs[orgId]?[id],
           self.now().timeIntervalSince(cached.fetchedAt) < Self.fileRefLifetime {
            return cached.fileRef
        }
        do {
            let fileRef = try await client.coursewareFileRef(id: id, orgId: orgId)
            self.fileRefs[orgId, default: [:]][id] = FileRefEntry(fileRef: fileRef, fetchedAt: self.now())
            return fileRef
        } catch {
            if CoursewareFailure.classify(error) == .unavailable { self.fileRefs[orgId]?[id] = nil }
            throw error
        }
    }

    // MARK: - Failure handling

    private func recover<Value: Sendable>(
        _ error: any Error,
        cached: Value?,
        evict: () -> Void
    ) throws -> CoursewareLoaded<Value> {
        if error is CancellationError { throw error }
        let failure = CoursewareFailure.classify(error)
        #if canImport(OSLog)
            // Status class only – never titles, texts or ids.
            self.logger.notice("Courseware request failed: \(String(describing: failure), privacy: .public)")
        #endif
        if failure == .unavailable { evict() }
        if failure.servesStaleCopy, let cached {
            return CoursewareLoaded(value: cached, isStale: true)
        }
        throw failure
    }
}
