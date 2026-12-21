//
//  FileProviderEnumerator.swift
//  StudAppFileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Lists one container of the app's location. The listing is loaded
//  once per enumerator and handed out in pages. Changes are not tracked:
//  a sync anchor expires after a short while, and the system then lists
//  the container again (see `FileProviderSyncAnchor`).
//

import FileProvider
import Foundation
import StudIpPlatform

/// Enumerates the root, a course, a folder or the (always empty) working set.
final class FileProviderEnumerator: NSObject, NSFileProviderEnumerator {
    private static let pageSize = 200

    private let node: FileProviderNode
    private let catalogs: CatalogProvider
    private let listing: ListingCache

    init(node: FileProviderNode, catalogs: CatalogProvider) {
        self.node = node
        self.catalogs = catalogs
        self.listing = ListingCache()
        super.init()
    }

    func invalidate() {
        Task { [listing] in await listing.reset() }
    }

    func enumerateItems(for observer: NSFileProviderEnumerationObserver, startingAt page: NSFileProviderPage) {
        let reply = UncheckedReply(observer)
        let node = self.node
        let catalogs = self.catalogs
        let listing = self.listing
        let start = page.rawValue
        Task {
            do {
                let items = try await listing.items { try await catalogs.current().children(of: node) }
                let slice = FileProviderPaging.page(items, startingAt: start, size: Self.pageSize)
                reply.call.didEnumerate(slice.items)
                reply.call.finishEnumerating(upTo: slice.next.map(NSFileProviderPage.init(_:)))
            } catch {
                reply.call.finishEnumeratingWithError(FileProviderErrorMapping.map(error))
            }
        }
    }

    func enumerateChanges(for observer: NSFileProviderChangeObserver, from anchor: NSFileProviderSyncAnchor) {
        // Nothing is tracked offline, so a working-set anchor never expires.
        if self.node == .workingSet || FileProviderSyncAnchor.isFresh(anchor.rawValue, now: Date()) {
            observer.finishEnumeratingChanges(upTo: anchor, moreComing: false)
        } else {
            // Makes the system list the container again, which also drops
            // items that disappeared on the server.
            observer.finishEnumeratingWithError(NSFileProviderError(.syncAnchorExpired))
        }
    }

    func currentSyncAnchor(completionHandler: @escaping (NSFileProviderSyncAnchor?) -> Void) {
        completionHandler(NSFileProviderSyncAnchor(FileProviderSyncAnchor.make(now: Date())))
    }
}

/// Holds a container's listing between the page requests of one enumeration.
private actor ListingCache {
    private var items: [FileProviderItem]?

    func items(load: @Sendable () async throws -> [FileProviderItem]) async throws -> [FileProviderItem] {
        if let items { return items }
        let loaded = try await load()
        self.items = loaded
        return loaded
    }

    func reset() {
        self.items = nil
    }
}
