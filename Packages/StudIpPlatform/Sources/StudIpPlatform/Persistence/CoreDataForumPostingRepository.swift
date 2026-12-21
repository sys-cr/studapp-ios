//
//  CoreDataForumPostingRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of ForumPostingRepository (schema v12).
//
//  Postings are scoped per discussion. Reactions always arrive with their
//  posting (one `?include=reactions` request), so they are stored inline as a
//  small JSON blob on the row rather than as a second entity; this keeps the
//  model to two forum entities and the reaction set always consistent with
//  its posting.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed posting store, scoped per organization and discussion.
public actor CoreDataForumPostingRepository: ForumPostingRepository {
    private static let entityName = "CDForumPosting"
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Writes

    public func upsertAll(_ postings: [ForumPosting]) async throws {
        guard postings.isNotEmpty else { return }
        try await self.controller.perform { context in
            try PersistenceController.upsertAll(
                postings,
                entityName: Self.entityName,
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { posting, entity in Self.apply(posting, to: entity) }
            )
        }
    }

    public func reconcile(_ postings: [ForumPosting], discussionId: String, orgId: String) async throws {
        try await self.controller.perform { context in
            let scoped = postings.filter { $0.orgId == orgId && $0.discussionId == discussionId }
            try PersistenceController.upsertAll(
                scoped,
                entityName: Self.entityName,
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { posting, entity in Self.apply(posting, to: entity) }
            )
            let keep = Set(scoped.map(\.id))
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@ AND discussionId == %@", orgId, discussionId)
            request.propertiesToFetch = ["id"]
            for object in try context.fetch(request) {
                let id = object.value(forKey: "id") as? String
                if id.map(keep.contains) != true { context.delete(object) }
            }
        }
    }

    // MARK: - Reads

    public func forDiscussion(_ discussionId: String, orgId: String) async throws -> [ForumPosting] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@ AND discussionId == %@", orgId, discussionId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "mkdate", ascending: true),
                NSSortDescriptor(key: "id", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    public func all(forOrgId orgId: String) async throws -> [ForumPosting] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "mkdate", ascending: true),
                NSSortDescriptor(key: "id", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static func apply(_ posting: ForumPosting, to entity: NSManagedObject) {
        entity.setValue(posting.id, forKey: "id")
        entity.setValue(posting.orgId, forKey: "orgId")
        entity.setValue(posting.discussionId, forKey: "discussionId")
        entity.setValue(posting.parentId, forKey: "parentId")
        entity.setValue(posting.bodyHtml, forKey: "bodyHtml")
        entity.setValue(posting.bodyPlain, forKey: "bodyPlain")
        entity.setValue(posting.isAnonymous, forKey: "isAnonymous")
        entity.setValue(posting.author?.id, forKey: "authorId")
        entity.setValue(posting.author?.name, forKey: "authorName")
        entity.setValue(posting.author?.avatarUrl, forKey: "authorAvatarURL")
        entity.setValue(self.encodeReactions(posting.reactions), forKey: "reactionsJson")
        entity.setValue(posting.mkdate, forKey: "mkdate")
        entity.setValue(posting.chdate, forKey: "chdate")
    }

    private static func toDomain(_ entity: NSManagedObject) -> ForumPosting {
        let author = (entity.value(forKey: "authorId") as? String).map { id in
            ForumAuthor(
                id: id,
                name: entity.value(forKey: "authorName") as? String ?? "",
                avatarUrl: entity.value(forKey: "authorAvatarURL") as? String
            )
        }
        return ForumPosting(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            discussionId: entity.value(forKey: "discussionId") as? String ?? "",
            parentId: entity.value(forKey: "parentId") as? String,
            bodyHtml: entity.value(forKey: "bodyHtml") as? String ?? "",
            bodyPlain: entity.value(forKey: "bodyPlain") as? String ?? "",
            isAnonymous: entity.value(forKey: "isAnonymous") as? Bool ?? false,
            author: author,
            reactions: Self.decodeReactions(entity.value(forKey: "reactionsJson") as? String),
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast
        )
    }

    // MARK: - Reactions (inline JSON)

    private static let reactionEncoder = JSONEncoder()
    private static let reactionDecoder = JSONDecoder()

    private static func encodeReactions(_ reactions: [ForumReaction]) -> String? {
        guard reactions.isNotEmpty else { return nil }
        guard let data = try? self.reactionEncoder.encode(reactions) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeReactions(_ json: String?) -> [ForumReaction] {
        guard let json, let data = json.data(using: .utf8) else { return [] }
        return (try? self.reactionDecoder.decode([ForumReaction].self, from: data)) ?? []
    }
}
