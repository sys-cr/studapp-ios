//
//  CoreDataScheduleSlotRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of the ``ScheduleSlotRepository`` protocol
//  (schema v3, entity `CDScheduleSlot`).
//
//  Persistence decisions:
//    - **`Origin`** is stored flat as two columns (`originType` +
//      `originCourseId`) – no JSON wrapping. `originType` is always
//      one of `"personal"` / `"course"`; `originCourseId` is set
//      exactly when `originType == "course"`.
//    - **``TimeOfDay``** is persisted as a `"HH:mm"` string – directly
//      convertible via ``TimeOfDay/init(parsing:)``. Lexically
//      sortable (`"08:15" < "09:00"`) because `Hour` is zero-padded.
//    - **``WeeklyRecurrence``** is `Codable` and is stored as a JSON
//      string in `recurrenceJson` – deliberately `nil` for personal
//      slots.
//    - **`locations`** as a JSON array string, same convention as
//      `Event.categoriesJson` – no `Transformable` attributes.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data implementation of ScheduleSlotRepository, scoped per organization.
public actor CoreDataScheduleSlotRepository: ScheduleSlotRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the slot or updates the existing row with the same id and organization.
    public func upsert(_ slot: ScheduleSlot) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: slot.id,
                orgId: slot.orgId,
                in: context
            )
            try Self.apply(slot, to: entity)
        }
    }

    /// Inserts or updates all slots in a single transaction.
    public func upsertAll(_ slots: [ScheduleSlot]) async throws {
        guard slots.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                slots,
                entityName: "CDScheduleSlot",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { slot, entity in try Self.apply(slot, to: entity) }
            )
        }
    }

    /// Syncs the organization's slots: upserts the given ones and deletes all others.
    public func replaceAll(forOrgId orgId: String, with slots: [ScheduleSlot]) async throws {
        try await self.controller.perform { context in
            // 1) Load all existing slots of the org – map by id.
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDScheduleSlot")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            let existing = try context.fetch(request)
            var existingById: [String: NSManagedObject] = [:]
            for entity in existing {
                if let id = entity.value(forKey: "id") as? String {
                    existingById[id] = entity
                }
            }

            // 2) Upsert fresh records + remove them from "existing".
            let freshIds = Set(slots.map(\.id))
            for slot in slots {
                let entity = existingById[slot.id] ?? NSEntityDescription.insertNewObject(
                    forEntityName: "CDScheduleSlot",
                    into: context
                )
                try Self.apply(slot, to: entity)
                existingById.removeValue(forKey: slot.id)
            }

            // 3) Delete stale records.
            for (_, stale) in existingById
                where freshIds.contains(stale.value(forKey: "id") as? String ?? "") == false {
                context.delete(stale)
            }
        }
    }

    // MARK: - Lookup

    /// Returns the cached slot with the given id, if any.
    public func find(id: String, orgId: String) async throws -> ScheduleSlot? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns all cached slots of the organization.
    public func all(forOrgId orgId: String) async throws -> [ScheduleSlot] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDScheduleSlot")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "weekday", ascending: true),
                NSSortDescriptor(key: "startWallclock", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns the cached slots on the given weekday.
    public func forWeekday(_ weekday: Int, orgId: String) async throws -> [ScheduleSlot] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDScheduleSlot")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND weekday == %d",
                orgId,
                weekday
            )
            request.sortDescriptors = [
                NSSortDescriptor(key: "startWallclock", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns the cached course-origin slots of a course, sorted by weekday and start time.
    public func forCourse(_ courseId: String, orgId: String) async throws -> [ScheduleSlot] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDScheduleSlot")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND originType == %@ AND originCourseId == %@",
                orgId,
                Self.originTypeCourse,
                courseId
            )
            request.sortDescriptors = [
                NSSortDescriptor(key: "weekday", ascending: true),
                NSSortDescriptor(key: "startWallclock", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Tenant-Cleanup

    /// Deletes all cached slots of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDScheduleSlot")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static let originTypePersonal = "personal"
    private static let originTypeCourse = "course"

    private static func fetchRequest(id: String, orgId: String) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDScheduleSlot")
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
            forEntityName: "CDScheduleSlot",
            into: context
        )
    }

    private static func apply(_ s: ScheduleSlot, to entity: NSManagedObject) throws {
        entity.setValue(s.id, forKey: "id")
        entity.setValue(s.orgId, forKey: "orgId")

        switch s.origin {
        case .personal:
            entity.setValue(self.originTypePersonal, forKey: "originType")
            entity.setValue(nil as String?, forKey: "originCourseId")
        case let .course(courseId):
            entity.setValue(self.originTypeCourse, forKey: "originType")
            entity.setValue(courseId, forKey: "originCourseId")
        }

        entity.setValue(s.title, forKey: "title")
        entity.setValue(s.description, forKey: "slotDescription")
        entity.setValue(Int16(s.weekday), forKey: "weekday")
        entity.setValue(s.start.description, forKey: "startWallclock")
        entity.setValue(s.end.description, forKey: "endWallclock")
        try entity.setValue(self.encodeRecurrence(s.recurrence), forKey: "recurrenceJson")
        try entity.setValue(self.encodeLocations(s.locations), forKey: "locationsJson")
        entity.setValue(s.colorHex, forKey: "colorHex")
    }

    private static func toDomain(_ entity: NSManagedObject) -> ScheduleSlot {
        let originType = entity.value(forKey: "originType") as? String ?? self.originTypePersonal
        let originCourseId = entity.value(forKey: "originCourseId") as? String

        let origin: ScheduleSlot.Origin = if originType == self.originTypeCourse, let courseId = originCourseId {
            .course(courseId: courseId)
        } else {
            .personal
        }

        let startRaw = entity.value(forKey: "startWallclock") as? String ?? "00:00"
        let endRaw = entity.value(forKey: "endWallclock") as? String ?? "00:00"
        let start = TimeOfDay(parsing: startRaw) ?? TimeOfDay.midnight
        let end = TimeOfDay(parsing: endRaw) ?? TimeOfDay.midnight

        let weekdayRaw = (entity.value(forKey: "weekday") as? Int16).map(Int.init) ?? 0

        let recurrenceJson = entity.value(forKey: "recurrenceJson") as? String
        let recurrence = (try? self.decodeRecurrence(recurrenceJson))

        let locationsJson = entity.value(forKey: "locationsJson") as? String ?? "[]"
        let locations = (try? self.decodeLocations(locationsJson)) ?? []

        return ScheduleSlot(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            origin: origin,
            title: entity.value(forKey: "title") as? String ?? "",
            description: entity.value(forKey: "slotDescription") as? String,
            weekday: max(0, min(6, weekdayRaw)),
            start: start,
            end: end,
            recurrence: recurrence,
            locations: locations,
            colorHex: entity.value(forKey: "colorHex") as? String
        )
    }

    private static func encodeRecurrence(_ recurrence: WeeklyRecurrence?) throws -> String? {
        guard let recurrence else { return nil }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(recurrence)
        return String(data: data, encoding: .utf8)
    }

    private static func decodeRecurrence(_ json: String?) throws -> WeeklyRecurrence? {
        guard let json, let data = json.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(WeeklyRecurrence.self, from: data)
    }

    private static func encodeLocations(_ locations: [String]) throws -> String {
        let data = try JSONEncoder().encode(locations)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    private static func decodeLocations(_ json: String) throws -> [String] {
        guard let data = json.data(using: .utf8) else { return [] }
        return try JSONDecoder().decode([String].self, from: data)
    }
}
