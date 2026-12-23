//
// CoreDataMessageRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of the MessageRepository protocol.
//
// Caches message **metadata only** – `CDMessage` deliberately has no
// body columns (schema v4 dropped them via lightweight migration). The
// body is fetched live and never written to disk (data minimisation).
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed message store, scoped per organization.
public actor CoreDataMessageRepository: MessageRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the message or updates the stored record with the same ID and organization.
    public func upsert(_ message: Message) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: message.id,
                orgId: message.orgId,
                in: context
            )
            Self.apply(message, to: entity)
        }
    }

    /// Upserts a batch of messages with a single keyed fetch.
    public func upsertAll(_ messages: [Message]) async throws {
        guard messages.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                messages,
                entityName: "CDMessage",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { message, entity in Self.apply(message, to: entity) }
            )
        }
    }

    /// Upserts `messages` and deletes the org's other rows in one save.
    public func reconcileAll(_ messages: [Message], orgId: String) async throws {
        try await self.controller.perform { context in
            try PersistenceController.upsertAll(
                messages.filter { $0.orgId == orgId },
                entityName: "CDMessage",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { message, entity in Self.apply(message, to: entity) }
            )
            try PersistenceController.deleteRows(
                of: orgId,
                entityName: "CDMessage",
                keeping: Set(messages.map(\.id)),
                in: context
            )
        }
    }

    // MARK: - Lookup

    /// Returns the stored message with the given ID in the organization, if any.
    public func find(id: String, orgId: String) async throws -> Message? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns all messages of the organization, newest first.
    public func all(forOrgId orgId: String) async throws -> [Message] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDMessage")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "mkdate", ascending: false)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Mark as Read

    /// Sets the read flag of a stored message; does nothing if it is not stored.
    public func setRead(_ value: Bool, forId id: String, orgId: String) async throws {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            guard let entity = try context.fetch(request).first else { return }
            entity.setValue(value, forKey: "isRead")
        }
    }

    // MARK: - Tenant cleanup

    /// Deletes all stored messages of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDMessage")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static func fetchRequest(id: String, orgId: String) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDMessage")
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
            forEntityName: "CDMessage",
            into: context
        )
    }

    private static func apply(_ m: Message, to entity: NSManagedObject) {
        entity.setValue(m.id, forKey: "id")
        entity.setValue(m.orgId, forKey: "orgId")
        entity.setValue(m.subject, forKey: "subject")
        // Message bodies are NEVER persisted (privacy: data minimisation).
        // Only metadata is cached for the list; the body is fetched live
        // from Stud.IP each time a message is opened – see
        // `MessageSyncService.fetchFullMessage(id:orgId:)`.
        entity.setValue(m.senderId, forKey: "senderId")
        entity.setValue(m.senderName, forKey: "senderName")
        entity.setValue(m.isRead, forKey: "isRead")
        entity.setValue(m.mkdate, forKey: "mkdate")
        entity.setValue(m.chdate, forKey: "chdate")
    }

    private static func toDomain(_ entity: NSManagedObject) -> Message {
        Message(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            subject: entity.value(forKey: "subject") as? String ?? "",
            // Bodies are not cached – always empty from the local store.
            bodyHtml: "",
            bodyPlain: "",
            senderId: entity.value(forKey: "senderId") as? String,
            senderName: entity.value(forKey: "senderName") as? String,
            isRead: entity.value(forKey: "isRead") as? Bool ?? false,
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast
        )
    }
}
