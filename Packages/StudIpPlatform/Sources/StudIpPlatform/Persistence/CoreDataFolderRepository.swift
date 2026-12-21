//
// CoreDataFolderRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of the FolderRepository protocol (schema
// v2, entity `CDFolder`).
//
// The Core Data attribute for `description` is named `folderDescription`
// because `description` collides with `NSObject.description`
// (`setValue(forKey: "description")` would fail there). This is an
// internal Core Data detail; the domain mapping hides the name mismatch.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data implementation of FolderRepository, scoped per organization.
public actor CoreDataFolderRepository: FolderRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the folder or updates the existing row with the same id and organization.
    public func upsert(_ folder: Folder) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: folder.id,
                orgId: folder.orgId,
                in: context
            )
            Self.apply(folder, to: entity)
        }
    }

    /// Inserts or updates all folders in a single transaction.
    public func upsertAll(_ folders: [Folder]) async throws {
        guard folders.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                folders,
                entityName: "CDFolder",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { folder, entity in Self.apply(folder, to: entity) }
            )
        }
    }

    // MARK: - Lookup

    /// Returns the cached folder with the given id, if any.
    public func find(id: String, orgId: String) async throws -> Folder? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns the cached child folders of `parentId`.
    public func children(
        ofParent parentId: String,
        orgId: String
    ) async throws -> [Folder] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFolder")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND parentId == %@",
                orgId,
                parentId
            )
            request.sortDescriptors = [Self.nameAscending]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns the cached top-level folders of a range (course or user), sorted by name.
    public func roots(
        forRangeId rangeId: String,
        orgId: String
    ) async throws -> [Folder] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFolder")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND rangeId == %@ AND parentId == nil",
                orgId,
                rangeId
            )
            request.sortDescriptors = [Self.nameAscending]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Tenant cleanup

    /// Deletes all cached folders of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFolder")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    /// Deletes the range's folders missing from `keepingIds` in one save
    /// and returns their ids.
    public func pruneRange(
        _ rangeId: String,
        orgId: String,
        keepingIds: Set<String>
    ) async throws -> Set<String> {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDFolder")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND rangeId == %@ AND NOT (id IN %@)",
                orgId,
                rangeId,
                keepingIds
            )
            var removed: Set<String> = []
            for entity in try context.fetch(request) {
                if let id = entity.value(forKey: "id") as? String { removed.insert(id) }
                context.delete(entity)
            }
            return removed
        }
    }

    // MARK: - Mapping

    private static let nameAscending = NSSortDescriptor(
        key: "name",
        ascending: true,
        selector: #selector(NSString.localizedCaseInsensitiveCompare(_:))
    )

    private static func fetchRequest(
        id: String,
        orgId: String
    ) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDFolder")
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
            forEntityName: "CDFolder",
            into: context
        )
    }

    private static func apply(_ folder: Folder, to entity: NSManagedObject) {
        entity.setValue(folder.id, forKey: "id")
        entity.setValue(folder.orgId, forKey: "orgId")
        entity.setValue(folder.parentId, forKey: "parentId")
        entity.setValue(folder.rangeId, forKey: "rangeId")
        entity.setValue(folder.rangeType, forKey: "rangeType")
        entity.setValue(folder.folderType, forKey: "folderType")
        entity.setValue(folder.name, forKey: "name")
        entity.setValue(folder.description, forKey: "folderDescription")
        entity.setValue(folder.isReadable, forKey: "isReadable")
        entity.setValue(folder.isWritable, forKey: "isWritable")
        entity.setValue(folder.isEmpty, forKey: "isEmpty")
        entity.setValue(folder.mkdate, forKey: "mkdate")
        entity.setValue(folder.chdate, forKey: "chdate")
    }

    private static func toDomain(_ entity: NSManagedObject) -> Folder {
        Folder(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            parentId: entity.value(forKey: "parentId") as? String,
            rangeId: entity.value(forKey: "rangeId") as? String,
            rangeType: entity.value(forKey: "rangeType") as? String,
            folderType: entity.value(forKey: "folderType") as? String ?? "StandardFolder",
            name: entity.value(forKey: "name") as? String ?? "unnamed",
            description: entity.value(forKey: "folderDescription") as? String ?? "",
            isReadable: entity.value(forKey: "isReadable") as? Bool ?? true,
            isWritable: entity.value(forKey: "isWritable") as? Bool ?? false,
            isEmpty: entity.value(forKey: "isEmpty") as? Bool ?? false,
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast
        )
    }
}
