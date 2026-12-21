//
//  FileProviderExtension.swift
//  StudAppFileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shows the signed-in user's Stud.IP files as the app's read-only
//  location in the Files app. Everything is listed live from the JSON:API
//  (see `FileProviderCatalog`); the app's local store is not opened.
//
//  Authentication: the extension reads the access token the app stored in
//  the shared Keychain group but never refreshes it – refresh tokens rotate
//  on use, and two processes refreshing at once could sign the user out.
//  A missing or expired token, a 401 or a signed-out app all answer
//  `notAuthenticated`; the Files app then offers to open the app,
//  whose next start renews the session.
//
//  Bundle ID: `de.studapp2.open.fileprovider`
//

import FileProvider
import Foundation
import StudIpPlatform

/// The File Provider extension of the app: read-only, online.
final class FileProviderExtension: NSObject, NSFileProviderReplicatedExtension {
    let domain: NSFileProviderDomain
    private let catalogs: CatalogProvider

    required init(domain: NSFileProviderDomain) {
        self.domain = domain
        self.catalogs = CatalogProvider()
        super.init()
    }

    func invalidate() {
        // Every request is a self-contained task; the system cancels them
        // through the progress objects it was handed.
    }

    // MARK: - Items

    func item(
        for identifier: NSFileProviderItemIdentifier,
        request: NSFileProviderRequest,
        completionHandler: @escaping (NSFileProviderItem?, Error?) -> Void
    ) -> Progress {
        let reply = UncheckedReply(completionHandler)
        if identifier == .rootContainer {
            reply.call(FileProviderItem.root(displayName: self.domain.displayName), nil)
            return Progress()
        }
        guard let node = FileProviderNode(identifier) else {
            reply.call(nil, NSFileProviderError(.noSuchItem))
            return Progress()
        }
        let catalogs = self.catalogs
        return Self.run {
            do {
                let item = try await catalogs.current().item(for: node)
                reply.call(item, nil)
            } catch {
                reply.call(nil, FileProviderErrorMapping.map(error))
            }
        }
    }

    func fetchContents(
        for itemIdentifier: NSFileProviderItemIdentifier,
        version requestedVersion: NSFileProviderItemVersion?,
        request: NSFileProviderRequest,
        completionHandler: @escaping (URL?, NSFileProviderItem?, Error?) -> Void
    ) -> Progress {
        let reply = UncheckedReply(completionHandler)
        guard case let .file(fileId) = FileProviderNode(itemIdentifier) else {
            reply.call(nil, nil, NSFileProviderError(.noSuchItem))
            return Progress()
        }
        let catalogs = self.catalogs
        let directory = self.downloadDirectory()
        return Self.run {
            do {
                let (url, item) = try await catalogs.current().downloadContent(fileId: fileId, into: directory)
                reply.call(url, item, nil)
            } catch {
                reply.call(nil, nil, FileProviderErrorMapping.map(error))
            }
        }
    }

    /// The system's temporary directory for this domain – on the same volume
    /// as the replicated files, so handing a file over is a move, not a copy.
    private func downloadDirectory() -> URL {
        let managed = try? NSFileProviderManager(for: self.domain)?.temporaryDirectoryURL()
        return managed ?? FileManager.default.temporaryDirectory
    }

    // MARK: - Writes (read-only location)

    func createItem(
        basedOn itemTemplate: NSFileProviderItem,
        fields: NSFileProviderItemFields,
        contents url: URL?,
        options: NSFileProviderCreateItemOptions = [],
        request: NSFileProviderRequest,
        completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void
    ) -> Progress {
        completionHandler(nil, [], false, CocoaError(.featureUnsupported))
        return Progress()
    }

    func modifyItem(
        _ item: NSFileProviderItem,
        baseVersion version: NSFileProviderItemVersion,
        changedFields: NSFileProviderItemFields,
        contents newContents: URL?,
        options: NSFileProviderModifyItemOptions = [],
        request: NSFileProviderRequest,
        completionHandler: @escaping (NSFileProviderItem?, NSFileProviderItemFields, Bool, Error?) -> Void
    ) -> Progress {
        completionHandler(nil, [], false, CocoaError(.featureUnsupported))
        return Progress()
    }

    func deleteItem(
        identifier: NSFileProviderItemIdentifier,
        baseVersion version: NSFileProviderItemVersion,
        options: NSFileProviderDeleteItemOptions = [],
        request: NSFileProviderRequest,
        completionHandler: @escaping (Error?) -> Void
    ) -> Progress {
        completionHandler(CocoaError(.featureUnsupported))
        return Progress()
    }

    // MARK: - Enumeration

    func enumerator(
        for containerItemIdentifier: NSFileProviderItemIdentifier,
        request: NSFileProviderRequest
    ) throws -> NSFileProviderEnumerator {
        guard let node = FileProviderNode(containerItemIdentifier) else {
            throw NSFileProviderError(.noSuchItem)
        }
        switch node {
        case .file:
            throw NSFileProviderError(.noSuchItem)
        case .root, .workingSet, .course, .folder:
            return FileProviderEnumerator(node: node, catalogs: self.catalogs)
        }
    }

    // MARK: - Helpers

    /// Runs `work` as a task the system can cancel through the returned progress.
    private static func run(_ work: @escaping @Sendable () async -> Void) -> Progress {
        let progress = Progress(totalUnitCount: 1)
        let task = Task {
            await work()
            progress.completedUnitCount = 1
        }
        progress.cancellationHandler = { task.cancel() }
        return progress
    }
}

/// Builds the catalog for the session the app published, once per
/// organisation. A signed-out app yields `notAuthenticated`.
actor CatalogProvider {
    private var catalog: FileProviderCatalog?
    private let tokenStorage = KeychainTokenStorage(accessGroup: KeychainTokenStorage.sharedAccessGroup())

    /// The catalog for the current session; re-checked on every call so a
    /// sign-out or an account switch takes effect immediately.
    func current() throws -> FileProviderCatalog {
        guard let store = FileProviderContextStore.shared() else {
            throw NSFileProviderError(.notAuthenticated)
        }
        let fresh = try FileProviderAccess.makeCatalog(
            store: store,
            tokenStorage: self.tokenStorage,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        )
        if let catalog = self.catalog, catalog.context == fresh.context {
            return catalog
        }
        self.catalog = fresh
        return fresh
    }
}

/// Carries a system completion handler into a task. The system accepts the
/// call from any thread and exactly once, which is how it is used here.
struct UncheckedReply<Handler>: @unchecked Sendable {
    let call: Handler

    init(_ call: Handler) {
        self.call = call
    }
}
