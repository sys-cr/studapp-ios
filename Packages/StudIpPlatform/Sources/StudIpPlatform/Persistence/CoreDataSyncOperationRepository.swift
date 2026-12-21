//
//  CoreDataSyncOperationRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of the SyncOperationRepository protocol.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed store for per-resource sync state, scoped per organization.
public actor CoreDataSyncOperationRepository: SyncOperationRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Lookup

    /// Returns the sync state for one resource of the organization, if any.
    public func find(orgId: String, resource: SyncResource) async throws -> SyncOperation? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(orgId: orgId, resource: resource)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns all sync states of the organization, sorted by resource.
    public func all(forOrgId orgId: String) async throws -> [SyncOperation] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDSyncOperation")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [NSSortDescriptor(key: "resource", ascending: true)]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Upsert

    /// Inserts or replaces the sync state for the operation's organization and resource.
    public func upsert(_ operation: SyncOperation) async throws {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(
                orgId: operation.orgId,
                resource: operation.resource
            )
            let entity = try context.fetch(request).first
                ?? NSEntityDescription.insertNewObject(
                    forEntityName: "CDSyncOperation",
                    into: context
                )
            Self.apply(operation, to: entity)
        }
    }

    // MARK: - Tenant-Cleanup

    /// Deletes all sync states of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDSyncOperation")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static func fetchRequest(
        orgId: String,
        resource: SyncResource
    ) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDSyncOperation")
        request.predicate = NSPredicate(
            format: "orgId == %@ AND resource == %@",
            orgId,
            resource.rawValue
        )
        request.fetchLimit = 1
        return request
    }

    private static func apply(_ op: SyncOperation, to entity: NSManagedObject) {
        entity.setValue(op.orgId, forKey: "orgId")
        entity.setValue(op.resource.rawValue, forKey: "resource")
        entity.setValue(op.lastSuccessAt, forKey: "lastSuccessAt")
        entity.setValue(op.lastAttemptAt, forKey: "lastAttemptAt")
        entity.setValue(op.filterUpdatedSince, forKey: "filterUpdatedSince")
        entity.setValue(op.status.rawValue, forKey: "status")
        entity.setValue(op.failureReason, forKey: "failureReason")
        entity.setValue(Int32(op.failureCount), forKey: "failureCount")
        entity.setValue(op.lastFullSyncAt, forKey: "lastFullSyncAt")
    }

    private static func toDomain(_ entity: NSManagedObject) -> SyncOperation {
        let resourceRaw = entity.value(forKey: "resource") as? String ?? ""
        let statusRaw = entity.value(forKey: "status") as? String ?? "idle"
        return SyncOperation(
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            resource: SyncResource(rawValue: resourceRaw) ?? .courses,
            lastSuccessAt: entity.value(forKey: "lastSuccessAt") as? Date,
            lastAttemptAt: entity.value(forKey: "lastAttemptAt") as? Date ?? .distantPast,
            filterUpdatedSince: entity.value(forKey: "filterUpdatedSince") as? Date,
            status: SyncStatus(rawValue: statusRaw) ?? .idle,
            failureReason: entity.value(forKey: "failureReason") as? String,
            failureCount: Int(entity.value(forKey: "failureCount") as? Int32 ?? 0),
            lastFullSyncAt: entity.value(forKey: "lastFullSyncAt") as? Date
        )
    }
}
