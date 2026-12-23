//
// CoreDataCourseRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of the CourseRepository protocol (schema
// v2, entity `CDCourse`).
//

import CoreData
import Foundation
import StudIpCore

/// Core Data implementation of CourseRepository, scoped per organization.
public actor CoreDataCourseRepository: CourseRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the course or updates the existing row with the same id and organization.
    public func upsert(_ course: Course) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: course.id,
                orgId: course.orgId,
                in: context
            )
            Self.apply(course, to: entity)
        }
    }

    /// Inserts or updates all courses in a single transaction.
    public func upsertAll(_ courses: [Course]) async throws {
        guard courses.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                courses,
                entityName: "CDCourse",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { course, entity in Self.apply(course, to: entity) }
            )
        }
    }

    // MARK: - Lookup

    /// Returns the cached course with the given id, if any.
    public func find(id: String, orgId: String) async throws -> Course? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns all cached courses of the organization, sorted by title.
    public func all(forOrgId orgId: String) async throws -> [Course] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDCourse")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [Self.titleAscending]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns the cached courses of one semester.
    ///
    /// Reads through the semester membership (`CDCourseSemester`), so a
    /// course the server lists in several semesters – unlimited courses,
    /// study groups – belongs to each of them, whichever was synced last.
    public func forSemester(
        _ semesterId: String,
        orgId: String
    ) async throws -> [Course] {
        try await self.controller.perform { context in
            let courseIds = try Self.memberCourseIds(semesterId: semesterId, orgId: orgId, in: context)
            guard courseIds.isNotEmpty else { return [] }
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDCourse")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND id IN %@",
                orgId,
                courseIds
            )
            request.sortDescriptors = [Self.titleAscending]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Replaces the semester's course set with the given slice in one transaction.
    ///
    /// The courses are upserted and the semester's membership is rewritten.
    /// A course that dropped out of this semester and belongs to no other
    /// one is deleted; courses still listed in another semester stay.
    public func replaceAllForSemester(
        _ semesterId: String,
        orgId: String,
        with courses: [Course]
    ) async throws {
        try await self.controller.perform { context in
            // Row-by-row deletes instead of `NSBatchDeleteRequest`: a batch
            // delete bypasses the context, so a read inside the same task
            // could still see the old rows. The sets are small (dozens of
            // rows per semester).
            let previousIds = try Self.memberCourseIds(semesterId: semesterId, orgId: orgId, in: context)
            let membershipRequest = Self.membershipRequest(orgId: orgId, semesterId: semesterId)
            for entity in try context.fetch(membershipRequest) {
                context.delete(entity)
            }

            try PersistenceController.upsertAll(
                courses,
                entityName: "CDCourse",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { course, entity in Self.apply(course, to: entity) }
            )
            for course in courses {
                let membership = NSEntityDescription.insertNewObject(
                    forEntityName: "CDCourseSemester",
                    into: context
                )
                membership.setValue(course.id, forKey: "courseId")
                membership.setValue(orgId, forKey: "orgId")
                membership.setValue(semesterId, forKey: "semesterId")
            }

            let droppedIds = Set(previousIds).subtracting(courses.map(\.id))
            guard droppedIds.isNotEmpty else { return }
            let stillListed = NSFetchRequest<NSManagedObject>(entityName: "CDCourseSemester")
            stillListed.predicate = NSPredicate(
                format: "orgId == %@ AND semesterId != %@ AND courseId IN %@",
                orgId,
                semesterId,
                Array(droppedIds)
            )
            let keptIds = try Set(context.fetch(stillListed).compactMap { $0.value(forKey: "courseId") as? String })
            let orphanRequest = NSFetchRequest<NSManagedObject>(entityName: "CDCourse")
            orphanRequest.predicate = NSPredicate(
                format: "orgId == %@ AND id IN %@",
                orgId,
                Array(droppedIds.subtracting(keptIds))
            )
            for entity in try context.fetch(orphanRequest) {
                context.delete(entity)
            }
        }
    }

    /// Sets the color group (0...8) of a cached course; no-op if the course is not cached
    /// or the value is outside Stud.IP's colour groups.
    public func updateColorGroup(
        _ value: Int,
        id: String,
        orgId: String
    ) async throws {
        guard Course.colorGroupRange.contains(value) else { return }
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            guard let entity = try context.fetch(request).first else {
                // Course not (yet) in the cache – color sync runs idempotently
                // and will try again on the next pass. Not an error.
                return
            }
            entity.setValue(Int16(value), forKey: "colorGroup")
        }
    }

    // MARK: - Tenant cleanup

    /// Deletes all cached courses of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            for entityName in ["CDCourse", "CDCourseSemester"] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entityName)
                request.predicate = NSPredicate(format: "orgId == %@", orgId)
                for entity in try context.fetch(request) {
                    context.delete(entity)
                }
            }
        }
    }

    // MARK: - Mapping

    private static func fetchRequest(
        id: String,
        orgId: String
    ) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDCourse")
        request.predicate = NSPredicate(
            format: "id == %@ AND orgId == %@",
            id,
            orgId
        )
        request.fetchLimit = 1
        return request
    }

    private static func membershipRequest(
        orgId: String,
        semesterId: String
    ) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDCourseSemester")
        request.predicate = NSPredicate(
            format: "orgId == %@ AND semesterId == %@",
            orgId,
            semesterId
        )
        return request
    }

    private static func memberCourseIds(
        semesterId: String,
        orgId: String,
        in context: NSManagedObjectContext
    ) throws -> [String] {
        try context.fetch(self.membershipRequest(orgId: orgId, semesterId: semesterId))
            .compactMap { $0.value(forKey: "courseId") as? String }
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
            forEntityName: "CDCourse",
            into: context
        )
    }

    private static let titleAscending = NSSortDescriptor(
        key: "title",
        ascending: true,
        selector: #selector(NSString.localizedCaseInsensitiveCompare(_:))
    )

    /// Stored while Stud.IP's colour group is not known yet – the schema
    /// default 0 would read back as group 0, which is a real colour.
    private static let unknownColorGroup: Int16 = -1

    private static func storedColorGroup(of entity: NSManagedObject) -> Int? {
        guard let raw = entity.value(forKey: "colorGroup") as? Int16 else { return nil }
        let group = Int(raw)
        return Course.colorGroupRange.contains(group) ? group : nil
    }

    /// Copies `course` onto `entity`. An unknown colour group never
    /// overwrites a stored one: course payloads carry no colour.
    private static func apply(_ course: Course, to entity: NSManagedObject) {
        entity.setValue(course.id, forKey: "id")
        entity.setValue(course.orgId, forKey: "orgId")
        entity.setValue(course.semesterId, forKey: "semesterId")
        entity.setValue(course.title, forKey: "title")
        entity.setValue(course.subtitle, forKey: "subtitle")
        entity.setValue(course.number, forKey: "number")
        // `descriptionHtml` is not a Core Data attribute (not in schema) –
        // The app currently renders course-detail descriptions only from the
        // plain-text fallback (defense in depth: HTML lands later with the
        // course detail view). We persist only what we currently need.
        entity.setValue(course.descriptionPlain, forKey: "descriptionPlain")
        entity.setValue(course.location, forKey: "location")
        entity.setValue(String(course.courseType), forKey: "type")
        if let group = course.colorGroup {
            entity.setValue(Int16(group), forKey: "colorGroup")
        } else if entity.isInserted {
            entity.setValue(Self.unknownColorGroup, forKey: "colorGroup")
        }
        entity.setValue(course.isStudyGroup, forKey: "isStudyGroup")
        entity.setValue(course.avatarURL?.absoluteString, forKey: "avatarURL")

        // `mkdate`/`chdate` are mandatory `Date` fields in the schema, but
        // Stud.IP's course schema does not currently expose them (see Course.php).
        // We set them to the time of first persistence as an anchor for
        // delta sync – not semantically correct but stable. Once Stud.IP's
        // schema emits the fields, `from(resource:)` will carry them and we
        // will set them here from `c`.
        if entity.value(forKey: "mkdate") == nil {
            let now = Date()
            entity.setValue(now, forKey: "mkdate")
            entity.setValue(now, forKey: "chdate")
        } else {
            entity.setValue(Date(), forKey: "chdate")
        }
    }

    private static func toDomain(_ entity: NSManagedObject) -> Course {
        let typeStr = entity.value(forKey: "type") as? String ?? "0"
        let typeInt = Int(typeStr) ?? 0
        let plain = entity.value(forKey: "descriptionPlain") as? String ?? ""
        return Course(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            semesterId: entity.value(forKey: "semesterId") as? String,
            title: entity.value(forKey: "title") as? String ?? "",
            subtitle: entity.value(forKey: "subtitle") as? String,
            number: entity.value(forKey: "number") as? String,
            descriptionHtml: "",
            descriptionPlain: plain,
            location: entity.value(forKey: "location") as? String,
            courseType: typeInt,
            colorGroup: Self.storedColorGroup(of: entity),
            isStudyGroup: entity.value(forKey: "isStudyGroup") as? Bool ?? false,
            avatarURL: (entity.value(forKey: "avatarURL") as? String).flatMap(URL.init(string:))
        )
    }
}
