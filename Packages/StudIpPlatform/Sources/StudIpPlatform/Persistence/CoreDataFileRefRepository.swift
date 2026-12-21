//
//  CoreDataFileRefRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of the ``FileRefRepository`` protocol
//  (schema v2, entity `CDFileRef`).
//
//  The Core Data attribute for `description` is named `fileDescription`
//  (see the rationale in `CoreDataFolderRepository`).
//

import CoreData
import Foundation
import StudIpCore

/// Core Data implementation of FileRefRepository, scoped per organization.
public actor CoreDataFileRefRepository: FileRefRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the file reference or updates the existing row with the same id and organization.
    public func upsert(_ fileRef: FileRef) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: fileRef.id,
                orgId: fileRef.orgId,
                in: context
            )
            Self.apply(fileRef, to: entity)
        }
    }

    /// Inserts or updates all file references in a single transaction.
    public func upsertAll(_ fileRefs: [FileRef]) async throws {
        guard fileRefs.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                fileRefs,
                entityName: "CDFileRef",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { fileRef, entity in Self.apply(fileRef, to: entity) }
            )
        }
    }

    // MARK: - Lookup

    /// Returns the cached file reference with the given id, if any.
    public func find(id: String, orgId: String) async throws -> FileRef? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns the cached file references of a folder.
    public func forFolder(
        _ folderId: String,
        orgId: String
    ) async throws -> [FileRef] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND folderId == %@",
                orgId,
                folderId
            )
            request.sortDescriptors = [Self.nameAscending]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Recent-Tracking

    /// Records the current time as the last-opened date of the file; no-op if it is not cached.
    public func markOpened(id: String, orgId: String) async throws {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            guard let entity = try context.fetch(request).first else { return }
            entity.setValue(Date(), forKey: "lastOpenedAt")
        }
    }

    /// Returns up to `limit` files that were opened locally, most recent first.
    public func recentlyOpened(orgId: String, limit: Int) async throws -> [FileRef] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND lastOpenedAt != nil",
                orgId
            )
            request.sortDescriptors = [Self.lastOpenedDescending]
            request.fetchLimit = max(limit, 0)
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns up to `limit` cached files, newest server creation date first.
    public func recentlyProvided(orgId: String, limit: Int) async throws -> [FileRef] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [Self.mkdateDescending]
            request.fetchLimit = max(limit, 0)
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns up to `limit` cached files owned by `userId`, newest first.
    public func uploadedByMe(
        userId: String,
        orgId: String,
        limit: Int
    ) async throws -> [FileRef] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND ownerId == %@",
                orgId,
                userId
            )
            request.sortDescriptors = [Self.mkdateDescending]
            request.fetchLimit = max(limit, 0)
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns up to `limit` files from the user's personal folders, newest first.
    public func personalFiles(
        userId: String,
        orgId: String,
        limit: Int
    ) async throws -> [FileRef] {
        try await self.controller.perform { context in
            // Step 1: resolve all folders with rangeType=="users" and
            // rangeId==userId – the personal area can span several folders
            // (Stud.IP's user root + subfolders, all with the same range).
            let folderRequest = NSFetchRequest<NSManagedObject>(entityName: "CDFolder")
            folderRequest.predicate = NSPredicate(
                format: "orgId == %@ AND rangeType == %@ AND rangeId == %@",
                orgId,
                "users",
                userId
            )
            let folders = try context.fetch(folderRequest)
            let folderIds: [String] = folders.compactMap {
                $0.value(forKey: "id") as? String
            }
            guard folderIds.isNotEmpty else { return [] }

            // Step 2: FileRefs with folderId IN <folder set>.
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND folderId IN %@",
                orgId,
                folderIds
            )
            request.sortDescriptors = [Self.mkdateDescending]
            request.fetchLimit = max(limit, 0)
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Tenant-Cleanup

    /// Deletes all cached file references of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Sync-Orphan-Cleanup

    /// Deletes the folder's cached file references whose ids are not in `keepingIds`.
    public func pruneFolder(
        _ folderId: String,
        orgId: String,
        keepingIds: Set<String>
    ) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
            // Core Data predicate: NOT (id IN keepingIds). With an empty
            // `keepingIds` set all FileRefs of the folder are deleted
            // (the server emptied the folder).
            if keepingIds.isEmpty {
                request.predicate = NSPredicate(
                    format: "orgId == %@ AND folderId == %@",
                    orgId,
                    folderId
                )
            } else {
                request.predicate = NSPredicate(
                    format: "orgId == %@ AND folderId == %@ AND NOT (id IN %@)",
                    orgId,
                    folderId,
                    keepingIds
                )
            }
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static let nameAscending = NSSortDescriptor(
        key: "name",
        ascending: true,
        selector: #selector(NSString.localizedCaseInsensitiveCompare(_:))
    )

    private static let lastOpenedDescending = NSSortDescriptor(
        key: "lastOpenedAt",
        ascending: false
    )

    private static let mkdateDescending = NSSortDescriptor(
        key: "mkdate",
        ascending: false
    )

    private static func fetchRequest(
        id: String,
        orgId: String
    ) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDFileRef")
        request.predicate = NSPredicate(
            format: "id == %@ AND orgId == %@",
            id,
            orgId
        )
        request.fetchLimit = 1
        return request
    }

    private static func findOrCreate(
        id: String,
        orgId: String,
        in context: NSManagedObjectContext
    ) throws -> NSManagedObject {
        let request = self.fetchRequest(id: id, orgId: orgId)
        if let existing = try context.fetch(request).first {
            return existing
        }
        return NSEntityDescription.insertNewObject(
            forEntityName: "CDFileRef",
            into: context
        )
    }

    private static func apply(_ fileRef: FileRef, to entity: NSManagedObject) {
        entity.setValue(fileRef.id, forKey: "id")
        entity.setValue(fileRef.orgId, forKey: "orgId")
        entity.setValue(fileRef.folderId, forKey: "folderId")
        entity.setValue(fileRef.name, forKey: "name")
        entity.setValue(fileRef.description, forKey: "fileDescription")
        entity.setValue(fileRef.filesize, forKey: "filesize")
        entity.setValue(fileRef.mimeType, forKey: "mimeType")
        entity.setValue(fileRef.isReadable, forKey: "isReadable")
        entity.setValue(fileRef.isDownloadable, forKey: "isDownloadable")
        entity.setValue(fileRef.downloadUrl, forKey: "downloadUrl")
        entity.setValue(fileRef.ownerId, forKey: "ownerId")
        // `lastOpenedAt` is maintained locally (see ``markOpened``) – don't
        // overwrite it on server sync, or the stamp is lost on the next refresh.
        if fileRef.lastOpenedAt != nil {
            entity.setValue(fileRef.lastOpenedAt, forKey: "lastOpenedAt")
        }
        entity.setValue(fileRef.mkdate, forKey: "mkdate")
        entity.setValue(fileRef.chdate, forKey: "chdate")
    }

    private static func toDomain(_ entity: NSManagedObject) -> FileRef {
        FileRef(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            folderId: entity.value(forKey: "folderId") as? String ?? "",
            name: entity.value(forKey: "name") as? String ?? "unnamed",
            description: entity.value(forKey: "fileDescription") as? String ?? "",
            filesize: entity.value(forKey: "filesize") as? Int64 ?? 0,
            mimeType: entity.value(forKey: "mimeType") as? String ?? "application/octet-stream",
            isReadable: entity.value(forKey: "isReadable") as? Bool ?? false,
            isDownloadable: entity.value(forKey: "isDownloadable") as? Bool ?? false,
            downloadUrl: entity.value(forKey: "downloadUrl") as? String,
            ownerId: entity.value(forKey: "ownerId") as? String,
            lastOpenedAt: entity.value(forKey: "lastOpenedAt") as? Date,
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast
        )
    }
}
