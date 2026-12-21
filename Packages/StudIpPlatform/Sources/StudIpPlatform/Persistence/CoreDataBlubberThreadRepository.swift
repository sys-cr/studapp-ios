//
// CoreDataBlubberThreadRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of BlubberThreadRepository. Server fields are
// replaced on every upsert; `localVisitedAt` and the per-channel sync
// state are client-owned and only change through their own setters.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed channel store, scoped per organization.
public actor CoreDataBlubberThreadRepository: BlubberThreadRepository {
    private static let entityName = "CDBlubberThread"
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Writes

    /// Inserts or updates channels; client-local fields of existing rows survive.
    public func upsertAll(_ threads: [BlubberThread]) async throws {
        guard threads.isNotEmpty else { return }
        try await self.controller.perform { context in
            try Self.upsert(threads, in: context)
        }
    }

    /// Upserts `threads` and deletes the org's other channels in one save.
    public func reconcileAll(_ threads: [BlubberThread], orgId: String) async throws {
        try await self.controller.perform { context in
            try Self.upsert(threads.filter { $0.orgId == orgId }, in: context)
            try PersistenceController.deleteRows(
                of: orgId,
                entityName: Self.entityName,
                keeping: Set(threads.map(\.id)),
                in: context
            )
        }
    }

    /// Stores the newest `mkdate` the user has seen.
    public func setLocalVisitedAt(_ date: Date, forId id: String, orgId: String) async throws {
        try await self.controller.perform { context in
            guard let entity = try context.fetch(Self.fetchRequest(id: id, orgId: orgId)).first else { return }
            entity.setValue(date, forKey: "localVisitedAt")
        }
    }

    /// Persists the channel's sync state as an opaque blob.
    public func setSyncState(_ state: BlubberChannelSyncState, forId id: String, orgId: String) async throws {
        let data = try JSONEncoder().encode(state)
        try await self.controller.perform { context in
            guard let entity = try context.fetch(Self.fetchRequest(id: id, orgId: orgId)).first else { return }
            entity.setValue(data, forKey: "syncState")
        }
    }

    /// Removes one channel.
    public func delete(id: String, orgId: String) async throws {
        try await self.controller.perform { context in
            for entity in try context.fetch(Self.fetchRequest(id: id, orgId: orgId)) {
                context.delete(entity)
            }
        }
    }

    /// Deletes all channels of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Reads

    /// Returns the channel with the given ID, if stored.
    public func find(id: String, orgId: String) async throws -> BlubberThread? {
        try await self.controller.perform { context in
            try context.fetch(Self.fetchRequest(id: id, orgId: orgId)).first.map(Self.toDomain)
        }
    }

    /// All channels, newest activity first, empty channels last.
    public func all(forOrgId orgId: String) async throws -> [BlubberThread] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "latestActivity", ascending: false),
                NSSortDescriptor(key: "mkdate", ascending: false)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// The course channel of `courseId`, if the server listed one.
    public func thread(forCourseId courseId: String, orgId: String) async throws -> BlubberThread? {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(
                format: "orgId == %@ AND contextType == %@ AND contextId == %@",
                orgId,
                BlubberContextType.course.rawValue,
                courseId
            )
            request.sortDescriptors = [NSSortDescriptor(key: "latestActivity", ascending: false)]
            request.fetchLimit = 1
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// The channel's sync state; `nil` before the first sync.
    public func syncState(forId id: String, orgId: String) async throws -> BlubberChannelSyncState? {
        let data: Data? = try await self.controller.perform { context in
            try context.fetch(Self.fetchRequest(id: id, orgId: orgId)).first?.value(forKey: "syncState") as? Data
        }
        return try data.map { try JSONDecoder().decode(BlubberChannelSyncState.self, from: $0) }
    }

    // MARK: - Mapping

    private static func upsert(_ threads: [BlubberThread], in context: NSManagedObjectContext) throws {
        try PersistenceController.upsertAll(
            threads,
            entityName: self.entityName,
            in: context,
            key: \.id,
            orgId: \.orgId,
            apply: { thread, entity in Self.apply(thread, to: entity) }
        )
    }

    private static func fetchRequest(id: String, orgId: String) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
        request.predicate = NSPredicate(format: "id == %@ AND orgId == %@", id, orgId)
        request.fetchLimit = 1
        return request
    }

    private static func apply(_ thread: BlubberThread, to entity: NSManagedObject) {
        entity.setValue(thread.id, forKey: "id")
        entity.setValue(thread.orgId, forKey: "orgId")
        entity.setValue(thread.contextType.rawValue, forKey: "contextType")
        entity.setValue(thread.contextId, forKey: "contextId")
        entity.setValue(thread.name, forKey: "name")
        entity.setValue(thread.bodyHtml, forKey: "bodyHtml")
        entity.setValue(thread.isCommentable, forKey: "isCommentable")
        entity.setValue(thread.isWritable, forKey: "isWritable")
        entity.setValue(thread.isFollowed, forKey: "isFollowed")
        entity.setValue(thread.latestActivity, forKey: "latestActivity")
        entity.setValue(thread.mkdate, forKey: "mkdate")
        entity.setValue(thread.chdate, forKey: "chdate")
        entity.setValue(thread.serverUnseenCount.map(NSNumber.init(value:)), forKey: "serverUnseenCount")
        // Client-owned: only written when the caller supplies a value.
        if let visitedAt = thread.localVisitedAt {
            entity.setValue(visitedAt, forKey: "localVisitedAt")
        }
    }

    private static func toDomain(_ entity: NSManagedObject) -> BlubberThread {
        BlubberThread(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            contextType: BlubberContextType(rawValue: entity.value(forKey: "contextType") as? String ?? "") ?? .public,
            contextId: entity.value(forKey: "contextId") as? String,
            name: entity.value(forKey: "name") as? String ?? "",
            bodyHtml: entity.value(forKey: "bodyHtml") as? String,
            isCommentable: entity.value(forKey: "isCommentable") as? Bool ?? false,
            isWritable: entity.value(forKey: "isWritable") as? Bool ?? false,
            isFollowed: entity.value(forKey: "isFollowed") as? Bool ?? false,
            latestActivity: entity.value(forKey: "latestActivity") as? Date,
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast,
            serverUnseenCount: (entity.value(forKey: "serverUnseenCount") as? NSNumber)?.intValue,
            localVisitedAt: entity.value(forKey: "localVisitedAt") as? Date
        )
    }
}
