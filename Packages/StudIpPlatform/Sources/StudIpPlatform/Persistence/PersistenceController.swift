//
//  PersistenceController.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data stack of the app.
//
//  Architecture:
//    - **`@unchecked Sendable` class** instead of an actor: Core Data uses
//      its own concurrency mechanisms internally (`performBackgroundTask`,
//      `viewContext` MainQueue), which do not tolerate `actor` wrapping.
//      Repository wrappers are `actor`-isolated and serialize their calls.
//    - **Lightweight migration enabled** – catches 95% of later schema
//      changes automatically.
//    - **NSURLIsExcludedFromBackupKey = true** on the store file: local
//      persistence is not mirrored into iCloud Backup / iTunes Backup;
//      only the Keychain stays in the backup (system default).
//
//  Constraints:
//    -  Core Data + Room, local only (no iCloud sync)
//    -  Backup exclusion
//    -  Systemic tenant isolation (orgId filter in every query)
//

import CoreData
import Foundation
import OSLog
import StudIpCore

/// Encapsulates the `NSPersistentContainer` and the view/background context.
///
/// Repository wrappers (`CoreDataSessionStateRepository` etc.) receive the
/// controller via init injection and run their operations on the
/// background context.
///
/// `@unchecked Sendable`: `container` is immutable and Core Data confines
/// context access to its own queues; the load error is guarded by a lock.
public final class PersistenceController: @unchecked Sendable {
    // MARK: - Logging

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "persistence"
    )

    // MARK: - Stack

    /// Core Data container. Backup-excluded, lightweight migration enabled.
    let container: NSPersistentContainer

    /// `true` if the store is an in-memory store (tests).
    public let isInMemory: Bool

    /// Set when `loadPersistentStores` reported a failure at start-up
    /// (corrupt store file, failed migration, unusable container). The
    /// stack then exists but holds no usable store: every repository
    /// operation fails from here on.
    ///
    /// Exposed so the app layer can escalate to "delete local data and
    /// sign in again" instead of silently degrading into an empty UI
    /// that looks like a signed-out state.
    public var storeLoadError: PersistenceError? {
        self.loadErrorLock.withLock { $0 }
    }

    /// `true` when the persistent store opened cleanly and the stack is
    /// usable.
    public var isStoreLoaded: Bool {
        self.storeLoadError == nil
    }

    private let loadErrorLock: OSAllocatedUnfairLock<PersistenceError?>

    // MARK: - Init

    /// Creates the stack.
    ///
    /// - Parameter inMemory: If `true`, the store is mapped to
    ///   `/dev/null` – data lives only for the process lifetime
    ///   (test stack).
    public init(inMemory: Bool = false) {
        self.isInMemory = inMemory
        let (container, loadError) = Self.makeContainer(inMemory: inMemory)
        self.container = container
        self.loadErrorLock = OSAllocatedUnfairLock(initialState: loadError)
        if inMemory == false {
            Self.applyBackupExclusion(for: self.container)
        }
    }

    // MARK: - Container setup

    /// Compiled model bundle (`StudApp.momd`) holding every model version.
    static var modelURL: URL? {
        Bundle.module.url(forResource: "StudApp", withExtension: "momd")
    }

    /// SQLite pragmas set on every open of the store.
    static let sqlitePragmas: [String: String] = ["secure_delete": "ON"]

    private static func makeContainer(inMemory: Bool) -> (NSPersistentContainer, PersistenceError?) {
        guard let modelURL = Self.modelURL,
              let model = NSManagedObjectModel(contentsOf: modelURL)
        else {
            preconditionFailure(
                "PersistenceController: StudApp.momd not found in Bundle.module – " +
                    "missing resource entry in Package.swift?"
            )
        }
        let container = NSPersistentContainer(name: "StudApp", managedObjectModel: model)

        let description = container.persistentStoreDescriptions.first
            ?? NSPersistentStoreDescription()

        // Lightweight migration enabled (catches 95% of later schema changes).
        description.shouldInferMappingModelAutomatically = true
        description.shouldMigrateStoreAutomatically = true

        // Data Protection on the SQLite store: `completeUntilFirstUserAuthentication`
        // means the file is encrypted at rest and stays unavailable
        // until the user has unlocked the device after a cold boot.
        // Background fetch / `BGAppRefreshTask` need this level (not
        // `.complete`) – `.complete` would lock the file again on every
        // screen lock and break background sync.
        // `NSPersistentStoreFileProtectionKey` is unavailable on macOS,
        // so the option is only applied on iOS hosts.
        #if os(iOS)
            description.setOption(
                FileProtectionType.completeUntilFirstUserAuthentication as NSObject,
                forKey: NSPersistentStoreFileProtectionKey
            )
        #endif

        // Deleted rows are overwritten with zeros instead of lingering in
        // free pages of the file (and of the WAL) until SQLite reuses them:
        // a signed-out account's messages must not be recoverable from
        // the store file.
        description.setOption(Self.sqlitePragmas as NSDictionary, forKey: NSSQLitePragmasOption)

        if inMemory {
            description.url = URL(fileURLWithPath: "/dev/null")
        }

        container.persistentStoreDescriptions = [description]
        let loadError = Self.loadStores(of: container)

        // We want `viewContext` writes to automatically pick up
        // background-context saves – simplifies UI refresh.
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy

        return (container, loadError)
    }

    /// Loads the configured stores and returns the captured failure, if any.
    /// `loadPersistentStores` calls back synchronously for a local
    /// SQLite/in-memory store, so the result is final when this returns.
    private static func loadStores(of container: NSPersistentContainer) -> PersistenceError? {
        var loadError: PersistenceError?
        container.loadPersistentStores { _, error in
            guard let error else { return }
            // A corrupt store file or failed migration: keep the failure so
            // the app layer can offer "delete data + sign in again" instead
            // of treating an unusable store as an empty one.
            self.logger.error("Core Data store load failed: \(error.localizedDescription, privacy: .public)")
            loadError = .containerUnavailable(reason: Self.diagnosticMarker(for: error))
        }
        return loadError
    }

    // MARK: - Store recovery

    /// Destroys the on-disk store (all local data of every organisation)
    /// and opens a fresh, empty one.
    ///
    /// Recovery path for an unreadable store: the app cannot migrate or
    /// wipe individual tenants when the store never opened.
    ///
    /// - Throws: `PersistenceError/containerUnavailable(reason:)` when the
    ///   fresh store cannot be opened either.
    public func recreateStore() throws {
        let coordinator = self.container.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try? coordinator.remove(store)
        }
        if let url = self.container.persistentStoreDescriptions.first?.url, url.isFileURL, self.isInMemory == false {
            do {
                try coordinator.destroyPersistentStore(at: url, type: .sqlite)
            } catch {
                Self.logger.error("Store destroy failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        let loadError = Self.loadStores(of: self.container)
        self.loadErrorLock.withLock { $0 = loadError }
        if let loadError { throw loadError }
        if self.isInMemory == false {
            Self.applyBackupExclusion(for: self.container)
        }
    }

    // MARK: - Backup exclusion

    /// Sets `NSURLIsExcludedFromBackupKey` on the store file. Stud.IP
    /// data must not end up in iCloud / iTunes backups because it is
    /// restorable from the server at any time and tenant migration between
    /// devices goes through the login flow, not through a backup restore.
    private static func applyBackupExclusion(for container: NSPersistentContainer) {
        guard let storeURL = container.persistentStoreDescriptions.first?.url,
              storeURL.isFileURL,
              FileManager.default.fileExists(atPath: storeURL.path)
        else {
            return
        }

        // SQLite in WAL mode keeps the latest transactions in `-wal` (and the
        // index in `-shm`) until a checkpoint – excluding only the main file
        // would still ship recent messages and chats to the backup. Runs on
        // every launch, so a sidecar recreated since then is covered again.
        for suffix in ["", "-wal", "-shm"] {
            var url = URL(fileURLWithPath: storeURL.path + suffix)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            do {
                try url.setResourceValues(values)
            } catch {
                self.logger.error("Backup exclusion failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Background-operations helper

    /// Runs an operation on a fresh background context.
    /// Used by the repository wrappers so every operation stays atomic
    /// within its own context lifetime.
    func perform<T: Sendable>(
        _ operation: @Sendable @escaping (NSManagedObjectContext) throws -> T
    ) async throws -> T {
        let container = self.container // capture, avoid self-reference
        return try await withCheckedThrowingContinuation { continuation in
            container.performBackgroundTask { context in
                context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
                do {
                    let result = try operation(context)
                    if context.hasChanges {
                        try context.save()
                    }
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: Self.mapped(error))
                }
            }
        }
    }

    /// Maps a thrown operation error onto `PersistenceError` without
    /// losing what actually failed.
    ///
    /// - A `PersistenceError` raised by a repository (schema drift,
    ///   migration failure) is passed through unchanged; folding it into
    ///   a generic write failure would erase the recovery hint the
    ///   caller needs.
    /// - Anything else keeps a diagnostic marker (Cocoa error domain +
    ///   code, validation key) rather than the bare type name. The marker
    ///   is deliberately free of record content, so it stays loggable.
    static func mapped(_ error: Error) -> PersistenceError {
        if let persistenceError = error as? PersistenceError { return persistenceError }
        return .writeFailed(reason: self.diagnosticMarker(for: error))
    }

    /// Short, PII-free description of an underlying error: `domain#code`
    /// plus, for Core Data validation failures, the offending attribute
    /// name. Never includes attribute *values*.
    static func diagnosticMarker(for error: Error) -> String {
        let nsError = error as NSError
        var marker = "\(nsError.domain)#\(nsError.code)"
        if let key = nsError.userInfo[NSValidationKeyErrorKey] as? String {
            marker += " key=\(key)"
        }
        return marker
    }

    // MARK: - Batch upsert

    /// Upper bound of ids per `IN` predicate. Keeps the generated SQL
    /// below the SQLite host-parameter ceiling on very large syncs
    /// (10 000+ file refs in one cascade) while still collapsing the
    /// per-element lookups into a handful of fetches.
    static let upsertFetchChunkSize = 500

    /// Tenant-scoped batch upsert shared by every Core Data repository.
    ///
    /// Resolves all existing rows with one keyed fetch per org (chunked)
    /// instead of one fetch per element, then applies each element to the
    /// matching row or to a freshly inserted one. Elements that repeat a
    /// key inside the same batch collapse onto the same row, matching the
    /// previous per-element `findOrCreate` behaviour.
    ///
    /// - Parameters:
    ///   - entityName: Core Data entity to upsert into.
    ///   - key: Identity of an element.
    ///   - orgId: Tenant of an element – every fetch stays org-scoped.
    ///   - apply: Writes the element onto its managed object.
    static func upsertAll<Element>(
        _ elements: [Element],
        entityName: String,
        in context: NSManagedObjectContext,
        key: (Element) -> String,
        orgId: (Element) -> String,
        apply: (Element, NSManagedObject) throws -> Void
    ) throws {
        guard elements.isNotEmpty else { return }
        var resolved = try self.existingObjects(
            for: elements,
            entityName: entityName,
            in: context,
            key: key,
            orgId: orgId
        )
        for element in elements {
            let cacheKey = Self.cacheKey(orgId: orgId(element), key: key(element))
            let object: NSManagedObject
            if let existing = resolved[cacheKey] {
                object = existing
            } else {
                object = NSEntityDescription.insertNewObject(
                    forEntityName: entityName,
                    into: context
                )
                resolved[cacheKey] = object
            }
            try apply(element, object)
        }
    }

    /// Deletes every row of `orgId` in `entityName` whose key is not in
    /// `keeping`. Used after a complete full fetch to drop rows the server
    /// no longer returns. Filters in memory, so a large `keeping` set never
    /// hits the SQLite host-parameter ceiling.
    static func deleteRows(
        of orgId: String,
        entityName: String,
        keeping: Set<String>,
        in context: NSManagedObjectContext
    ) throws {
        let request = NSFetchRequest<NSManagedObject>(entityName: entityName)
        request.predicate = NSPredicate(format: "orgId == %@", orgId)
        request.propertiesToFetch = ["id"]
        for object in try context.fetch(request) {
            let key = object.value(forKey: "id") as? String
            if key.map(keeping.contains) != true {
                context.delete(object)
            }
        }
    }

    /// Fetches the already-persisted rows for `elements`, keyed by
    /// org + identity. One fetch per org and chunk.
    private static func existingObjects<Element>(
        for elements: [Element],
        entityName: String,
        in context: NSManagedObjectContext,
        key: (Element) -> String,
        orgId: (Element) -> String
    ) throws -> [String: NSManagedObject] {
        var result: [String: NSManagedObject] = [:]
        let byOrg = Dictionary(grouping: elements, by: orgId)
        for (org, group) in byOrg {
            let keys = Array(Set(group.map(key)))
            for start in stride(from: 0, to: keys.count, by: self.upsertFetchChunkSize) {
                let chunk = Array(keys[start ..< min(start + self.upsertFetchChunkSize, keys.count)])
                let request = NSFetchRequest<NSManagedObject>(entityName: entityName)
                request.predicate = NSPredicate(
                    format: "id IN %@ AND orgId == %@",
                    chunk,
                    org
                )
                request.returnsObjectsAsFaults = false
                for object in try context.fetch(request) {
                    guard let objectKey = object.value(forKey: "id") as? String else { continue }
                    result[Self.cacheKey(orgId: org, key: objectKey)] = object
                }
            }
        }
        return result
    }

    /// Composite lookup key. `\u{1F}` (unit separator) cannot occur in a
    /// Stud.IP id or an org slug, so the two halves stay unambiguous.
    private static func cacheKey(orgId: String, key: String) -> String {
        "\(orgId)\u{1F}\(key)"
    }

    // MARK: - Tenant cleanup (logout / GDPR Art. 17)

    /// Deletes **all** tenant-scoped data of an org. The single source of truth
    /// for the logout and GDPR Art. 17 ("delete all local data") wipes.
    ///
    /// Covers every entity that carries an `orgId` attribute – derived from the
    /// model at runtime, not a hand-maintained list. A hardcoded list can
    /// miss PII entities (e.g. the private inbox `CDMessage`) and leave them
    /// on disk after logout / "delete all data"; deriving the set from the
    /// schema makes that class of drift impossible and auto-covers any
    /// future org-scoped entity (see `PersistenceControllerWipeTests`).
    public func deleteAllData(forOrgId orgId: String) async throws {
        let entityNames = Self.orgScopedEntityNames(in: self.container.managedObjectModel)
        try await self.perform { context in
            for entityName in entityNames {
                let request = NSFetchRequest<NSFetchRequestResult>(entityName: entityName)
                request.predicate = NSPredicate(format: "orgId == %@", orgId)
                let batch = NSBatchDeleteRequest(fetchRequest: request)
                batch.resultType = .resultTypeObjectIDs
                _ = try context.execute(batch)
            }
        }
    }

    /// Names of every entity in `model` that carries an `orgId` attribute and is
    /// therefore tenant-scoped. Entities without `orgId` hold no per-tenant rows.
    static func orgScopedEntityNames(in model: NSManagedObjectModel) -> [String] {
        model.entities.compactMap { entity in
            guard let name = entity.name else { return nil }
            return entity.attributesByName["orgId"] != nil ? name : nil
        }
    }
}
