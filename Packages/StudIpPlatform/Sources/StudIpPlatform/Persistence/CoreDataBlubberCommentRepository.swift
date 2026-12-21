//
// CoreDataBlubberCommentRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of BlubberCommentRepository. Reads are
// windowed (`threadId`, `mkdate` index) so a channel with tens of
// thousands of comments never loads as a whole.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed comment store, scoped per organization.
public actor CoreDataBlubberCommentRepository: BlubberCommentRepository {
    private static let entityName = "CDBlubberComment"
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Writes

    /// Inserts or replaces comments with a single keyed fetch.
    public func upsertAll(_ comments: [BlubberComment]) async throws {
        guard comments.isNotEmpty else { return }
        try await self.controller.perform { context in
            try PersistenceController.upsertAll(
                comments,
                entityName: Self.entityName,
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { comment, entity in Self.apply(comment, to: entity) }
            )
        }
    }

    /// Removes the given comments.
    public func delete(ids: Set<String>, orgId: String) async throws {
        guard ids.isNotEmpty else { return }
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@ AND id IN %@", orgId, Array(ids))
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    /// Removes every comment of the channel.
    public func deleteAll(threadId: String, orgId: String) async throws {
        try await self.deleteMatching(format: "orgId == %@ AND threadId == %@", arguments: [orgId, threadId])
    }

    /// Removes every comment of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.deleteMatching(format: "orgId == %@", arguments: [orgId])
    }

    // MARK: - Reads

    /// Newest `limit` comments strictly older than `before`, timeline order.
    public func window(threadId: String, orgId: String, before: Date?, limit: Int) async throws -> [BlubberComment] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = Self.windowPredicate(threadId: threadId, orgId: orgId, before: before)
            request.sortDescriptors = [
                NSSortDescriptor(key: "mkdate", ascending: false),
                NSSortDescriptor(key: "id", ascending: false)
            ]
            request.fetchLimit = limit
            return try context.fetch(request).map(Self.toDomain).reversed()
        }
    }

    /// Every stored comment of the channel in timeline order.
    public func all(threadId: String, orgId: String) async throws -> [BlubberComment] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = Self.windowPredicate(threadId: threadId, orgId: orgId, before: nil)
            request.sortDescriptors = [
                NSSortDescriptor(key: "mkdate", ascending: true),
                NSSortDescriptor(key: "id", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Number of stored comments in the channel.
    public func count(threadId: String, orgId: String) async throws -> Int {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = Self.windowPredicate(threadId: threadId, orgId: orgId, before: nil)
            return try context.count(for: request)
        }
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

    private static func windowPredicate(threadId: String, orgId: String, before: Date?) -> NSPredicate {
        guard let before else {
            return NSPredicate(format: "orgId == %@ AND threadId == %@", orgId, threadId)
        }
        return NSPredicate(format: "orgId == %@ AND threadId == %@ AND mkdate < %@", orgId, threadId, before as NSDate)
    }

    private static func apply(_ comment: BlubberComment, to entity: NSManagedObject) {
        entity.setValue(comment.id, forKey: "id")
        entity.setValue(comment.orgId, forKey: "orgId")
        entity.setValue(comment.threadId, forKey: "threadId")
        entity.setValue(comment.authorId, forKey: "authorId")
        entity.setValue(comment.authorName, forKey: "authorName")
        entity.setValue(comment.authorAvatarURL?.absoluteString, forKey: "authorAvatarURL")
        entity.setValue(comment.bodyHtml, forKey: "bodyHtml")
        entity.setValue(comment.bodyPlain, forKey: "bodyPlain")
        entity.setValue(comment.contentRaw, forKey: "contentRaw")
        entity.setValue(comment.isWritable, forKey: "isWritable")
        entity.setValue(comment.mkdate, forKey: "mkdate")
        entity.setValue(comment.chdate, forKey: "chdate")
    }

    private static func toDomain(_ entity: NSManagedObject) -> BlubberComment {
        BlubberComment(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            threadId: entity.value(forKey: "threadId") as? String ?? "",
            authorId: entity.value(forKey: "authorId") as? String,
            authorName: entity.value(forKey: "authorName") as? String,
            bodyHtml: entity.value(forKey: "bodyHtml") as? String ?? "",
            bodyPlain: entity.value(forKey: "bodyPlain") as? String ?? "",
            contentRaw: entity.value(forKey: "contentRaw") as? String ?? "",
            isWritable: entity.value(forKey: "isWritable") as? Bool ?? false,
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast,
            authorAvatarURL: (entity.value(forKey: "authorAvatarURL") as? String).flatMap(URL.init(string:))
        )
    }
}
