//
// CoreDataSemesterRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of the SemesterRepository protocol
// (schema v2, entity `CDSemester`).
//

import CoreData
import Foundation
import StudIpCore

/// Core Data implementation of SemesterRepository, scoped per organization.
public actor CoreDataSemesterRepository: SemesterRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the semester or updates the existing row with the same id and organization.
    public func upsert(_ semester: Semester) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: semester.id,
                orgId: semester.orgId,
                in: context
            )
            Self.apply(semester, to: entity)
        }
    }

    /// Inserts or updates all semesters in a single transaction.
    public func upsertAll(_ semesters: [Semester]) async throws {
        guard semesters.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                semesters,
                entityName: "CDSemester",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { semester, entity in Self.apply(semester, to: entity) }
            )
        }
    }

    // MARK: - Lookup

    /// Returns the cached semester with the given id, if any.
    public func find(id: String, orgId: String) async throws -> Semester? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns all cached semesters of the organization.
    public func all(forOrgId orgId: String) async throws -> [Semester] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDSemester")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "start", ascending: true),
                NSSortDescriptor(key: "id", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns the semester flagged as current; the later start wins if several are flagged.
    public func current(forOrgId orgId: String) async throws -> Semester? {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDSemester")
            // `isCurrent` is server truth. If multiple rows are true
            // (server bug), the one with the later `start` wins – minimizes
            // mis-display risk in the transition between two semesters.
            request.predicate = NSPredicate(format: "orgId == %@ AND isCurrent == YES", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "start", ascending: false)
            ]
            request.fetchLimit = 1
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    // MARK: - Tenant cleanup

    /// Deletes all cached semesters of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDSemester")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static func fetchRequest(
        id: String,
        orgId: String
    ) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDSemester")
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
            forEntityName: "CDSemester",
            into: context
        )
    }

    private static func apply(_ semester: Semester, to entity: NSManagedObject) {
        entity.setValue(semester.id, forKey: "id")
        entity.setValue(semester.orgId, forKey: "orgId")
        entity.setValue(semester.title, forKey: "title")
        entity.setValue(semester.token, forKey: "token")
        entity.setValue(semester.start, forKey: "start")
        entity.setValue(semester.end, forKey: "end")
        entity.setValue(semester.startOfLectures, forKey: "startOfLectures")
        entity.setValue(semester.endOfLectures, forKey: "endOfLectures")
        entity.setValue(semester.visible, forKey: "visible")
        entity.setValue(semester.isCurrent, forKey: "isCurrent")
    }

    private static func toDomain(_ entity: NSManagedObject) -> Semester {
        Semester(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            title: entity.value(forKey: "title") as? String ?? "",
            token: entity.value(forKey: "token") as? String ?? "",
            start: entity.value(forKey: "start") as? Date ?? .distantPast,
            end: entity.value(forKey: "end") as? Date ?? .distantPast,
            startOfLectures: entity.value(forKey: "startOfLectures") as? Date ?? .distantPast,
            endOfLectures: entity.value(forKey: "endOfLectures") as? Date ?? .distantPast,
            visible: entity.value(forKey: "visible") as? Bool ?? true,
            isCurrent: entity.value(forKey: "isCurrent") as? Bool ?? false
        )
    }
}
