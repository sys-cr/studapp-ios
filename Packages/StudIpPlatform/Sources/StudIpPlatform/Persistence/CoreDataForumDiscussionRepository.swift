//
//  CoreDataForumDiscussionRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of ForumDiscussionRepository (schema v12).
//
//  Discussions are scoped per course. `reconcile` replaces a course's whole
//  set in one save (drops threads the server no longer returns). The author
//  and the discussion type are flattened onto the row and rebuilt on read.
//  Sort order matches the server: sticky first, then by activity descending.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed discussion store, scoped per organization and course.
public actor CoreDataForumDiscussionRepository: ForumDiscussionRepository {
    private static let entityName = "CDForumDiscussion"
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Writes

    public func upsertAll(_ discussions: [ForumDiscussion]) async throws {
        guard discussions.isNotEmpty else { return }
        try await self.controller.perform { context in
            try PersistenceController.upsertAll(
                discussions,
                entityName: Self.entityName,
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { discussion, entity in Self.apply(discussion, to: entity) }
            )
        }
    }

    public func reconcile(_ discussions: [ForumDiscussion], courseId: String, orgId: String) async throws {
        try await self.controller.perform { context in
            let scoped = discussions.filter { $0.orgId == orgId && $0.courseId == courseId }
            try PersistenceController.upsertAll(
                scoped,
                entityName: Self.entityName,
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { discussion, entity in Self.apply(discussion, to: entity) }
            )
            // Drop the course's rows that vanished server-side. Scoped by
            // course, so another course's discussions are never touched.
            let keep = Set(scoped.map(\.id))
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "orgId == %@ AND courseId == %@", orgId, courseId)
            request.propertiesToFetch = ["id"]
            for object in try context.fetch(request) {
                let id = object.value(forKey: "id") as? String
                if id.map(keep.contains) != true { context.delete(object) }
            }
        }
    }

    // MARK: - Reads

    public func find(id: String, orgId: String) async throws -> ForumDiscussion? {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: "id == %@ AND orgId == %@", id, orgId)
            request.fetchLimit = 1
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    public func all(forCourseId courseId: String, orgId: String) async throws -> [ForumDiscussion] {
        try await self.fetchSorted(format: "orgId == %@ AND courseId == %@", args: [orgId, courseId])
    }

    public func all(forOrgId orgId: String) async throws -> [ForumDiscussion] {
        try await self.fetchSorted(format: "orgId == %@", args: [orgId])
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

    // MARK: - Helpers

    /// Sticky first, then most recent activity first, then newest change.
    private func fetchSorted(format: String, args: [String]) async throws -> [ForumDiscussion] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: Self.entityName)
            request.predicate = NSPredicate(format: format, argumentArray: args)
            request.sortDescriptors = [
                NSSortDescriptor(key: "isSticky", ascending: false),
                NSSortDescriptor(key: "recentActivity", ascending: false),
                NSSortDescriptor(key: "chdate", ascending: false)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    private static func apply(_ discussion: ForumDiscussion, to entity: NSManagedObject) {
        entity.setValue(discussion.id, forKey: "id")
        entity.setValue(discussion.orgId, forKey: "orgId")
        entity.setValue(discussion.courseId, forKey: "courseId")
        entity.setValue(discussion.topicId, forKey: "topicId")
        entity.setValue(discussion.title, forKey: "title")
        entity.setValue(discussion.isSticky, forKey: "isSticky")
        entity.setValue(discussion.isClosed, forKey: "isClosed")
        entity.setValue(discussion.author?.id, forKey: "authorId")
        entity.setValue(discussion.author?.name, forKey: "authorName")
        entity.setValue(discussion.author?.avatarUrl, forKey: "authorAvatarURL")
        entity.setValue(discussion.discussionType?.id, forKey: "typeId")
        entity.setValue(discussion.discussionType?.name, forKey: "typeName")
        entity.setValue(discussion.discussionType?.icon, forKey: "typeIcon")
        entity.setValue(Int32(discussion.postingsCount), forKey: "postingsCount")
        entity.setValue(Int32(discussion.unreadPostingsCount), forKey: "unreadPostingsCount")
        entity.setValue(discussion.recentActivity, forKey: "recentActivity")
        entity.setValue(discussion.mkdate, forKey: "mkdate")
        entity.setValue(discussion.chdate, forKey: "chdate")
        entity.setValue(discussion.isMine, forKey: "isMine")
        entity.setValue(discussion.isSubscribed, forKey: "isSubscribed")
    }

    private static func toDomain(_ entity: NSManagedObject) -> ForumDiscussion {
        let author = (entity.value(forKey: "authorId") as? String).map { id in
            ForumAuthor(
                id: id,
                name: entity.value(forKey: "authorName") as? String ?? "",
                avatarUrl: entity.value(forKey: "authorAvatarURL") as? String
            )
        }
        let type = (entity.value(forKey: "typeId") as? String).map { id in
            ForumDiscussionType(
                id: id,
                name: entity.value(forKey: "typeName") as? String ?? "",
                icon: entity.value(forKey: "typeIcon") as? String
            )
        }
        return ForumDiscussion(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            courseId: entity.value(forKey: "courseId") as? String ?? "",
            topicId: entity.value(forKey: "topicId") as? String,
            title: entity.value(forKey: "title") as? String ?? "",
            isSticky: entity.value(forKey: "isSticky") as? Bool ?? false,
            isClosed: entity.value(forKey: "isClosed") as? Bool ?? false,
            author: author,
            discussionType: type,
            postingsCount: Int(entity.value(forKey: "postingsCount") as? Int32 ?? 0),
            unreadPostingsCount: Int(entity.value(forKey: "unreadPostingsCount") as? Int32 ?? 0),
            recentActivity: entity.value(forKey: "recentActivity") as? Date,
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast,
            isMine: entity.value(forKey: "isMine") as? Bool ?? false,
            isSubscribed: entity.value(forKey: "isSubscribed") as? Bool ?? false
        )
    }
}
