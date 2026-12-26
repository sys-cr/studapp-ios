//
//  JsonApiClient+Courseware.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The read path of the Courseware:
//    GET /courses/{id}/courseware-units?include=structural-element
//    GET /courseware-structural-elements/{rootId}/descendants (If-None-Match)
//    GET /courseware-structural-elements/{id}?include=containers,containers.blocks
//    GET /file-refs/{id}
//  Deliberately not used: `/children` (does not filter by read rights),
//  `/courses/{id}/courseware` (an arbitrary first unit) and
//  `include=…file-refs` (6.3 answers 400).
//
//  Every id is validated before a path is built; every answer is capped at
//  5 MiB; paging follows `links.next` only on the same origin, at most
//  500 pages.
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Answer of a conditional tree request.
public enum CoursewareTreeFetch: Sendable {
    /// `304`: the tree the caller holds is current.
    case notModified
    /// The pages below the root, in server order, and the validator to send
    /// next time (`nil` when the tree did not fit one page).
    case fresh(nodes: [CoursewareNode], isTruncated: Bool, etag: String?)
}

public extension JsonApiClient {
    /// Readable units of a course with their root pages, sorted by `position`.
    /// For display only: a chain of pages that ends too soon is not reported.
    func coursewareUnits(courseId: String) async throws -> [CoursewareUnit] {
        guard CoursewareIds.isValidCourseId(courseId) else { throw Self.invalidCoursewareId() }
        let firstURL = try Self.buildURL(
            base: self.baseURL,
            path: "courses/\(courseId)/courseware-units",
            filters: [:],
            includes: ["structural-element"],
            pageSize: CoursewareLimits.unitPageSize
        )
        var primary: [[String: Any]] = []
        var included: [[String: Any]] = []
        var pages = PaginationGuard(first: firstURL)
        var url: URL? = firstURL
        while let current = url, primary.count < CoursewareLimits.maxUnits {
            try Task.checkCancellation()
            let answer = try await self.coursewareGet(current)
            let document = try Self.coursewareDocument(answer.body)
            primary += document.primary
            included += document.included
            url = try? self.nextPage(document.next, admittedBy: &pages)
        }
        return CoursewareDecoder.units(primary: primary, included: included)
    }

    /// The pages below `rootId`. With `etag`, a `304` comes back as
    /// ``CoursewareTreeFetch/notModified`` without decoding anything.
    func coursewareDescendants(rootId: String, etag: String?) async throws -> CoursewareTreeFetch {
        guard CoursewareIds.isValidNumeric(rootId) else { throw Self.invalidCoursewareId() }
        let firstURL = try Self.buildURL(
            base: self.baseURL,
            path: "courseware-structural-elements/\(rootId)/descendants",
            filters: [:],
            includes: [],
            pageSize: CoursewareLimits.treePageSize
        )
        var raw: [[String: Any]] = []
        var pages = PaginationGuard(first: firstURL)
        var url: URL? = firstURL
        var hasMore = false
        var firstEtag: String?
        var pageCount = 0
        while let current = url, raw.count <= CoursewareLimits.maxTreeNodes {
            try Task.checkCancellation()
            let headers = pageCount == 0 ? etag.map { ["If-None-Match": $0] } ?? [:] : [:]
            let answer = try await self.coursewareGet(current, headers: headers, acceptsNotModified: pageCount == 0)
            if answer.status == 304 { return .notModified }
            if pageCount == 0 { firstEtag = answer.response.value(forHTTPHeaderField: "ETag") }
            pageCount += 1
            let document = try Self.coursewareDocument(answer.body)
            raw += document.primary
            hasMore = document.next != nil
            url = try? self.nextPage(document.next, admittedBy: &pages)
        }
        let isTruncated = raw.count > CoursewareLimits.maxTreeNodes || hasMore
        let nodes = CoursewareDecoder.nodes(Array(raw.prefix(CoursewareLimits.maxTreeNodes)))
        // A validator of the first page says nothing about the later ones.
        return .fresh(
            nodes: nodes,
            isTruncated: isTruncated,
            etag: pageCount == 1 && isTruncated == false ? firstEtag : nil
        )
    }

    /// One page with its sections and blocks, in one request.
    ///
    /// Opening a page sets "last visited" for the person in the web
    /// (`COURSEWARE_LAST_ELEMENT`); that is intended – the web resumes there.
    func coursewarePage(id: String) async throws -> CoursewarePage {
        guard CoursewareIds.isValidNumeric(id) else { throw Self.invalidCoursewareId() }
        let url = try Self.buildURL(
            base: self.baseURL,
            path: "courseware-structural-elements/\(id)",
            filters: [:],
            includes: ["containers", "containers.blocks"],
            pageSize: nil
        )
        let answer = try await self.coursewareGet(url)
        do {
            return try CoursewareDecoder.page(Self.coursewareDocument(answer.body), instanceHost: self.baseURL.host)
        } catch is CoursewareDecodingError {
            throw Self.rejectedCoursewareContent()
        }
    }

    /// Metadata of a file a block points at (`is-downloadable`, `chdate`, size).
    func coursewareFileRef(id: String, orgId: String) async throws -> FileRef {
        guard CoursewareIds.isValidFileId(id) else { throw Self.invalidCoursewareId() }
        let url = try Self.buildURL(
            base: self.baseURL,
            path: "file-refs/\(id)",
            filters: [:],
            includes: [],
            pageSize: nil
        )
        let answer = try await self.coursewareGet(url)
        let document: JsonApiDocument<FileRefResource>
        do {
            document = try Self.decodeDocument(FileRefResource.self, from: answer.body)
        } catch {
            throw Self.rejectedCoursewareContent()
        }
        // The folder is not needed to show or open the file, and the record
        // is never stored, so a missing `parent` relationship does not
        // reject it.
        guard let resource = document.data.items.first, resource.id == id,
              let fileRef = FileRef.from(resource: resource, orgId: orgId, folderId: resource.parentId ?? "")
        else { throw Self.rejectedCoursewareContent() }
        return fileRef
    }
}

extension JsonApiClient {
    /// GET with the 5 MiB cap and one retry after a token refresh. A 2xx
    /// HTML page is a redirect to the login page and counts as 401.
    func coursewareGet(
        _ url: URL,
        headers: [String: String] = [:],
        acceptsNotModified: Bool = false
    ) async throws -> (status: Int, body: Data, response: HTTPURLResponse) {
        var attemptedRefresh = false
        while true {
            let answer = try await self.sendDetailed(
                method: "GET", url: url, body: nil, extraHeaders: headers, limit: CoursewareLimits.maxResponseBytes
            )
            if answer.status == 401, attemptedRefresh == false, let hook = self.onUnauthorized {
                attemptedRefresh = true
                try await hook()
                continue
            }
            if answer.status == 304, acceptsNotModified { return answer }
            guard (200 ..< 300).contains(answer.status) else {
                throw Self.parseError(status: answer.status, data: answer.body)
            }
            let contentType = (answer.response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if contentType.contains("text/html") {
                throw JsonApiError(status: 401, code: "login_redirect", title: "Login page instead of JSON:API")
            }
            return answer
        }
    }

    static func coursewareDocument(_ data: Data) throws -> CoursewareDocument {
        do {
            return try CoursewareDocument(data: data)
        } catch {
            throw self.rejectedCoursewareContent()
        }
    }

    static func rejectedCoursewareContent() -> JsonApiError {
        JsonApiError(status: -1, code: "decode", title: "Courseware answer not readable")
    }

    static func invalidCoursewareId() -> JsonApiError {
        JsonApiError(status: -1, code: "invalid_id", title: "Invalid Courseware id")
    }
}
