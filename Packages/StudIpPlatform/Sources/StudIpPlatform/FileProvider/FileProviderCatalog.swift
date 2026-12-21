//
//  FileProviderCatalog.swift
//  StudIpPlatform / FileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Online, read-only view of the signed-in user's Stud.IP files for the
//  File Provider extension. Everything is listed live from the JSON:API;
//  the app's local store is not opened.
//
//  Tree:
//    root   → the courses of the current semester (all own courses when
//             the server names no current semester)
//    course → the content of the course's Stud.IP root folder
//    folder → its subfolders and file references
//

import FileProvider
import Foundation
import OSLog
import StudIpCore

/// Lists and fetches the items of the app's File Provider domain.
public actor FileProviderCatalog {
    /// The session this catalog lists.
    public nonisolated let context: FileProviderContext
    private let client: JsonApiClient
    private let tokenProvider: @Sendable () async throws -> String
    private let downloadSession: URLSession
    private let now: @Sendable () -> Date
    private let appVersion: String?

    /// The node each seen Stud.IP folder is shown as: a course's root folder
    /// is shown as the course, any other folder as itself. Spares the
    /// parent lookups of items that were listed before.
    private var folderNodes: [String: FileProviderNode] = [:]

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "fileprovider")

    /// - Parameters:
    ///   - context: The session the app published.
    ///   - tokenProvider: Delivers the access token for each request. Throws
    ///     when there is no usable token; nothing is refreshed here.
    ///   - apiSession: Transport for JSON:API requests.
    ///   - downloadSession: Transport for file content.
    ///   - appVersion: The app's version, announced with every request.
    ///   - now: Clock, injectable for tests.
    public init(
        context: FileProviderContext,
        tokenProvider: @Sendable @escaping () async throws -> String,
        apiSession: URLSession = .studAppHardened,
        downloadSession: URLSession = .studAppFileProviderContent,
        appVersion: String? = nil,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.context = context
        self.tokenProvider = tokenProvider
        self.downloadSession = downloadSession
        self.appVersion = appVersion
        self.now = now
        // No 401 hook: a rejected token ends the request (see FileProviderAccess).
        self.client = JsonApiClient(
            baseURL: context.jsonApiBaseURL,
            tokenProvider: tokenProvider,
            appVersion: appVersion,
            session: apiSession,
            now: now
        )
    }

    // MARK: - Listing

    /// The items directly inside `node`, folders first, each group by name.
    /// Errors arrive already mapped for the Files app.
    public func children(of node: FileProviderNode) async throws -> [FileProviderItem] {
        do {
            let items: [FileProviderItem]
            switch node {
            case .root: items = try await self.courses()
            case .workingSet: items = []
            case let .course(id): items = try await self.courseContent(courseId: id)
            case let .folder(id): items = try await self.folderContent(folderId: id)
            case .file: throw NSFileProviderError(.noSuchItem)
            }
            return Self.sorted(items)
        } catch {
            throw self.mapped(error)
        }
    }

    /// Current metadata of a single item. The root and the working set are
    /// answered by the extension itself.
    public func item(for node: FileProviderNode) async throws -> FileProviderItem {
        do {
            switch node {
            case .root, .workingSet:
                throw NSFileProviderError(.noSuchItem)
            case let .course(id):
                return try await FileProviderItem.course(self.single(CourseResource.self, at: "courses/\(id)"))
            case let .folder(id):
                return try await self.folderItem(folderId: id)
            case let .file(id):
                let resource = try await self.single(FileRefResource.self, at: "file-refs/\(id)")
                return try await self.fileItem(resource)
            }
        } catch {
            throw self.mapped(error)
        }
    }

    private func courses() async throws -> [FileProviderItem] {
        let userId = try await self.client.currentUserId()
        // A missing semester list only costs the filter, not the listing.
        let semesters = await (try? self.collect(SemesterResource.self, at: "semesters")) ?? []
        let filters = Self.currentSemesterId(in: semesters, now: self.now()).map { ["semester": $0] } ?? [:]
        let courses = try await self.collect(CourseResource.self, at: "users/\(userId)/courses", filters: filters)
        return courses.map(FileProviderItem.course)
    }

    private func courseContent(courseId: String) async throws -> [FileProviderItem] {
        let course = FileProviderNode.course(courseId)
        let folders = try await self.emptyIfForbidden {
            try await self.collect(FolderResource.self, at: "courses/\(courseId)/folders")
        }
        let rootIds = Set(folders.filter { $0.parentId == nil }.map(\.id))
        for folder in folders {
            self.folderNodes[folder.id] = rootIds.contains(folder.id) ? course : .folder(folder.id)
        }
        let subfolders = folders.filter { folder in
            folder.parentId.map(rootIds.contains) ?? false
        }
        var files: [FileRefResource] = []
        for rootId in rootIds.sorted() {
            files += try await self.emptyIfForbidden {
                try await self.collect(FileRefResource.self, at: "folders/\(rootId)/file-refs")
            }
        }
        return Self.visible(subfolders).map { FileProviderItem.folder($0, parent: course) }
            + Self.visible(files).map { FileProviderItem.file($0, parent: course) }
    }

    private func folderContent(folderId: String) async throws -> [FileProviderItem] {
        let parent = FileProviderNode.folder(folderId)
        let subfolders = try await self.emptyIfForbidden {
            try await self.collect(FolderResource.self, at: "folders/\(folderId)/folders")
        }
        for folder in subfolders {
            self.folderNodes[folder.id] = .folder(folder.id)
        }
        let files = try await self.emptyIfForbidden {
            try await self.collect(FileRefResource.self, at: "folders/\(folderId)/file-refs")
        }
        return Self.visible(subfolders).map { FileProviderItem.folder($0, parent: parent) }
            + Self.visible(files).map { FileProviderItem.file($0, parent: parent) }
    }

    // MARK: - Single items

    private func folderItem(folderId: String) async throws -> FileProviderItem {
        let resource = try await self.single(FolderResource.self, at: "folders/\(folderId)")
        // A course's root folder is shown as the course, never as an item.
        guard let parentId = resource.parentId else { throw NSFileProviderError(.noSuchItem) }
        return try await FileProviderItem.folder(resource, parent: self.node(forFolder: parentId))
    }

    private func fileItem(_ resource: FileRefResource) async throws -> FileProviderItem {
        guard let parentId = resource.parentId else { throw NSFileProviderError(.noSuchItem) }
        return try await FileProviderItem.file(resource, parent: self.node(forFolder: parentId))
    }

    /// The node a Stud.IP folder is shown as – looked up once, then cached.
    private func node(forFolder folderId: String) async throws -> FileProviderNode {
        if let known = self.folderNodes[folderId] { return known }
        let folder = try await self.single(FolderResource.self, at: "folders/\(folderId)")
        let node: FileProviderNode
        if folder.parentId != nil {
            node = .folder(folderId)
        } else if folder.rangeType == "courses", let courseId = folder.rangeId {
            node = .course(courseId)
        } else {
            // Personal or institute root folders are outside this tree.
            throw NSFileProviderError(.noSuchItem)
        }
        self.folderNodes[folderId] = node
        return node
    }

    // MARK: - Content

    /// Downloads a file's content into `directory` and returns the local URL
    /// together with the item's current metadata. The content route is built
    /// from the organisation's base URL; the server-supplied download URL is
    /// never followed.
    public func downloadContent(fileId: String, into directory: URL) async throws -> (URL, FileProviderItem) {
        do {
            let resource = try await self.single(FileRefResource.self, at: "file-refs/\(fileId)")
            guard resource.isDownloadable != false else { throw CocoaError(.fileReadNoPermission) }
            let item = try await self.fileItem(resource)
            let url = self.context.jsonApiBaseURL
                .appendingPathComponent("file-refs", isDirectory: true)
                .appendingPathComponent(fileId, isDirectory: true)
                .appendingPathComponent("content")
            var request = URLRequest(url: url)
            request.announceAppVersion(self.appVersion)
            try await request.setValue("Bearer \(self.tokenProvider())", forHTTPHeaderField: "Authorization")
            let (temporary, response) = try await self.downloadSession.download(for: request)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try Self.validateContentResponse(
                response,
                origin: self.context.jsonApiBaseURL,
                expectedMimeType: resource.mimeType
            )
            let destination = directory.appendingPathComponent(UUID().uuidString, isDirectory: false)
            try FileManager.default.moveItem(at: temporary, to: destination)
            return (destination, item)
        } catch {
            throw self.mapped(error)
        }
    }

    /// Accepts only a successful response from the organisation's own origin
    /// that is not a login page standing in for the file.
    static func validateContentResponse(_ response: URLResponse, origin: URL, expectedMimeType: String) throws {
        guard let http = response as? HTTPURLResponse else { throw NSFileProviderError(.serverUnreachable) }
        guard let final = http.url, SameOriginRedirectPolicy.isSameOrigin(final, origin) else {
            throw NSFileProviderError(.cannotSynchronize)
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            throw JsonApiError(status: http.statusCode)
        }
        let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.hasPrefix("text/html"), expectedMimeType.lowercased().hasPrefix("text/html") == false {
            throw NSFileProviderError(.notAuthenticated)
        }
    }

    // MARK: - Transport helpers

    private func single<R: JsonApiResource>(_ type: R.Type, at path: String) async throws -> R {
        let document = try await self.client.fetch(type, at: path)
        switch document.data {
        case let .single(resource):
            return resource
        case let .collection(resources):
            guard let first = resources.first else { throw NSFileProviderError(.noSuchItem) }
            return first
        }
    }

    /// Every page of a collection, at the page size negotiated for this
    /// organisation, falling back to the documented size once if refused.
    private func collect<R: JsonApiResource>(
        _ type: R.Type,
        at path: String,
        filters: [String: String] = [:]
    ) async throws -> [R] {
        let attempted = await self.client.pageSize()
        do {
            return try await self.client.collectPages(type, at: path, filters: filters, pageSize: attempted)
        } catch {
            guard await self.client.demotePageSize(after: error) else { throw error }
            let lowered = await self.client.pageSize()
            return try await self.client.collectPages(type, at: path, filters: filters, pageSize: lowered)
        }
    }

    /// A container the account may not open is shown empty rather than as
    /// an error.
    private func emptyIfForbidden<R>(_ load: () async throws -> [R]) async throws -> [R] {
        do {
            return try await load()
        } catch let error as JsonApiError where error.status == 403 {
            return []
        }
    }

    private func mapped(_ error: Error) -> Error {
        let mapped = FileProviderErrorMapping.map(error)
        if let apiError = error as? JsonApiError {
            Self.logger.notice("request failed with status \(apiError.status, privacy: .public)")
        }
        return mapped
    }

    // MARK: - Pure helpers

    /// The semester the server marks as current, else the one running at
    /// `now`; `nil` when neither exists.
    static func currentSemesterId(in semesters: [SemesterResource], now: Date) -> String? {
        let visible = semesters.filter(\.visible)
        if let current = visible.first(where: \.isCurrent) { return current.id }
        return visible.first { $0.start <= now && now <= $0.end }?.id
    }

    private static func visible(_ folders: [FolderResource]) -> [FolderResource] {
        folders.filter(\.isReadable)
    }

    private static func visible(_ files: [FileRefResource]) -> [FileRefResource] {
        files.filter { $0.isReadable != false && $0.isDownloadable != false }
    }

    private static func sorted(_ items: [FileProviderItem]) -> [FileProviderItem] {
        items.sorted { lhs, rhs in
            let lhsFolder = lhs.contentType == .folder
            if lhsFolder != (rhs.contentType == .folder) { return lhsFolder }
            let order = lhs.filename.localizedStandardCompare(rhs.filename)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.itemIdentifier.rawValue < rhs.itemIdentifier.rawValue
        }
    }
}
