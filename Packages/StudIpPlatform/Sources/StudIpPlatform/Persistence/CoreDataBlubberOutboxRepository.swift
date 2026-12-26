//
// CoreDataBlubberOutboxRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of BlubberOutboxRepository. The delivery state
// is stored as JSON so the enum can grow without a schema migration.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed outbox, scoped per organization.
public actor CoreDataBlubberOutboxRepository: BlubberOutboxRepository {
    private static let entityName = "CDBlubberOutboxItem"
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    /// Inserts or replaces an item.
    public func save(_ item: BlubberOutboxItem) async throws {
        let stateJson = try JSONEncoder().encode(StoredState(
            state: item.state,
            foreignCommentIds: item.foreignCommentIds
        ))
        .base64EncodedString()
        try await self.controller.perform { context in
            try PersistenceController.upsertAll(
                [item],
                entityName: Self.entityName,
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { item, entity in Self.apply(item, stateJson: stateJson, to: entity) }
            )
        }
    }

    /// Every queued item of the organization, oldest first.
    public func all(forOrgId orgId: String) async throws -> [BlubberOutboxItem] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: true)]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Removes one item.
    public func remove(id: String, orgId: String) async throws {
        try await self.deleteMatching(format: "id == %@ AND orgId == %@", arguments: [id, orgId])
    }

    /// Removes every item of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.deleteMatching(format: "orgId == %@", arguments: [orgId])
    }

    // MARK: - Helpers

    private func deleteMatching(format: String, arguments: [String]) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: format, argumentArray: arguments)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    /// What the `stateJson` column holds.
    private struct StoredState: Codable {
        let state: BlubberOutboxItem.State
        let foreignCommentIds: Set<String>

        /// Reads the column; rows of earlier versions hold the bare state.
        static func decode(_ data: Data) throws -> StoredState {
            if let stored = try? JSONDecoder().decode(StoredState.self, from: data) { return stored }
            return try StoredState(
                state: JSONDecoder().decode(BlubberOutboxItem.State.self, from: data),
                foreignCommentIds: []
            )
        }
    }

    private static func apply(_ item: BlubberOutboxItem, stateJson: String, to entity: NSManagedObject) {
        entity.setValue(item.id, forKey: "id")
        entity.setValue(item.orgId, forKey: "orgId")
        entity.setValue(item.threadId, forKey: "threadId")
        entity.setValue(item.authorId, forKey: "authorId")
        entity.setValue(item.content, forKey: "content")
        entity.setValue(item.createdAt, forKey: "createdAt")
        entity.setValue(Int32(item.attempt), forKey: "attempt")
        entity.setValue(stateJson, forKey: "stateJson")
    }

    private static func toDomain(_ entity: NSManagedObject) -> BlubberOutboxItem {
        let stateJson = entity.value(forKey: "stateJson") as? String ?? ""
        let stateData = Data(base64Encoded: stateJson) ?? Data()
        // The text is the person's: with an unreadable state it is shown as
        // not sent, and one such row does not hide the others.
        let stored = (try? StoredState.decode(stateData))
            ?? StoredState(state: .failed(status: 0), foreignCommentIds: [])
        return BlubberOutboxItem(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            threadId: entity.value(forKey: "threadId") as? String ?? "",
            authorId: entity.value(forKey: "authorId") as? String ?? "",
            content: entity.value(forKey: "content") as? String ?? "",
            createdAt: entity.value(forKey: "createdAt") as? Date ?? .distantPast,
            attempt: (entity.value(forKey: "attempt") as? NSNumber)?.intValue ?? 0,
            state: stored.state,
            foreignCommentIds: stored.foreignCommentIds
        )
    }
}
