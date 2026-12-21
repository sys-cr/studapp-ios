//
//  CoreDataAnnouncementRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of the AnnouncementRepository protocol.
//
//  Schema v2 (`CDAnnouncement`) is activated via lightweight migration
//  – V1 stores receive the new entity automatically on first launch.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed announcement store, scoped per organization.
public actor CoreDataAnnouncementRepository: AnnouncementRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the announcement or updates the stored record with the same ID and organization.
    public func upsert(_ announcement: Announcement) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: announcement.id,
                orgId: announcement.orgId,
                in: context
            )
            Self.apply(announcement, to: entity, assignments: .merge)
        }
    }

    /// Upserts a batch of announcements with a single keyed fetch.
    public func upsertAll(_ announcements: [Announcement]) async throws {
        guard announcements.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                announcements,
                entityName: "CDAnnouncement",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { announcement, entity in Self.apply(announcement, to: entity, assignments: .merge) }
            )
        }
    }

    /// Upserts `announcements` and deletes the org's other rows in one save.
    public func reconcileAll(_ announcements: [Announcement], orgId: String) async throws {
        try await self.controller.perform { context in
            try PersistenceController.upsertAll(
                announcements.filter { $0.orgId == orgId },
                entityName: "CDAnnouncement",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { announcement, entity in Self.apply(announcement, to: entity, assignments: .replace) }
            )
            try PersistenceController.deleteRows(
                of: orgId,
                entityName: "CDAnnouncement",
                keeping: Set(announcements.map(\.id)),
                in: context
            )
        }
    }

    // MARK: - Lookup

    /// Returns the stored announcement with the given ID in the organization, if any.
    public func find(id: String, orgId: String) async throws -> Announcement? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns all announcements of the organization, newest change first.
    public func all(forOrgId orgId: String) async throws -> [Announcement] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDAnnouncement")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "chdate", ascending: false)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns the announcements of one course, newest change first – also
    /// those published in several courses at once.
    public func forSeminar(_ seminarId: String, orgId: String) async throws -> [Announcement] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDAnnouncement")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND (seminarId == %@ OR courseIds CONTAINS %@)",
                orgId,
                seminarId,
                Self.encodeCourseIds([seminarId])
            )
            request.sortDescriptors = [
                NSSortDescriptor(key: "chdate", ascending: false)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Removal

    /// Deletes the announcement with the given ID in the organization, if stored.
    public func delete(id: String, orgId: String) async throws {
        try await self.controller.perform { context in
            for entity in try context.fetch(Self.fetchRequest(id: id, orgId: orgId)) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Tenant cleanup

    /// Deletes all stored announcements of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDAnnouncement")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static func fetchRequest(id: String, orgId: String) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDAnnouncement")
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
            forEntityName: "CDAnnouncement",
            into: context
        )
    }

    /// How a write treats the stored course assignments.
    private enum Assignments {
        /// Partial fetch: add to the stored courses, keep a stored
        /// `seminarId` over `nil`.
        case merge
        /// Complete fetch: the passed assignments are all there are.
        case replace
    }

    private static func apply(_ a: Announcement, to entity: NSManagedObject, assignments: Assignments) {
        var courseIds = a.courseIds
        var seminarId = a.seminarId
        if assignments == .merge {
            courseIds.formUnion(self.decodeCourseIds(entity.value(forKey: "courseIds") as? String))
            seminarId = seminarId ?? entity.value(forKey: "seminarId") as? String
        }
        entity.setValue(a.id, forKey: "id")
        entity.setValue(a.orgId, forKey: "orgId")
        entity.setValue(seminarId, forKey: "seminarId")
        entity.setValue(courseIds.isEmpty ? nil : self.encodeCourseIds(courseIds), forKey: "courseIds")
        entity.setValue(a.topic, forKey: "topic")
        entity.setValue(a.bodyHtml, forKey: "bodyHtml")
        entity.setValue(a.bodyPlain, forKey: "bodyPlain")
        entity.setValue(a.mkdate, forKey: "mkdate")
        entity.setValue(a.chdate, forKey: "chdate")
        entity.setValue(a.expire, forKey: "expire")
    }

    private static func toDomain(_ entity: NSManagedObject) -> Announcement {
        Announcement(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            seminarId: entity.value(forKey: "seminarId") as? String,
            topic: entity.value(forKey: "topic") as? String ?? "",
            bodyHtml: entity.value(forKey: "bodyHtml") as? String ?? "",
            bodyPlain: entity.value(forKey: "bodyPlain") as? String ?? "",
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast,
            expire: entity.value(forKey: "expire") as? Date,
            courseIds: self.decodeCourseIds(entity.value(forKey: "courseIds") as? String)
                .union([entity.value(forKey: "seminarId") as? String].compactMap { $0 })
        )
    }

    /// `|a|b|` – delimited on both sides so `CONTAINS "|a|"` never matches
    /// a course id that merely contains `a`. Stud.IP ids are hex, so `|`
    /// cannot occur in one.
    private static func encodeCourseIds(_ ids: Set<String>) -> String {
        "|" + ids.sorted().joined(separator: "|") + "|"
    }

    private static func decodeCourseIds(_ raw: String?) -> Set<String> {
        Set((raw ?? "").split(separator: "|").map(String.init))
    }
}
