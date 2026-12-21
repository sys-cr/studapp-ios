//
//  CoreDataEventRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of the EventRepository protocol (schema
//  v2, entity `CDEvent`).
//
//  `categories` are persisted as a JSON string in `categoriesJson` –
//  a deliberate simplification over a `Transformable` attribute, since a
//  JSON string works without registering a value transformer and is
//  fast enough for the list sizes of Stud.IP categories (<= 5 strings per event).
//

import CoreData
import Foundation
import StudIpCore

/// Core Data backed event store, scoped per organization.
public actor CoreDataEventRepository: EventRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts the event or updates the stored record with the same ID and organization.
    public func upsert(_ event: Event) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(
                id: event.id,
                orgId: event.orgId,
                in: context
            )
            try Self.apply(event, to: entity)
        }
    }

    /// Upserts a batch of events with a single keyed fetch.
    public func upsertAll(_ events: [Event]) async throws {
        guard events.isNotEmpty else { return }
        try await self.controller.perform { context in
            // Single keyed fetch for the whole batch instead of one
            // lookup per element (see `PersistenceController.upsertAll`).
            try PersistenceController.upsertAll(
                events,
                entityName: "CDEvent",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { event, entity in try Self.apply(event, to: entity) }
            )
        }
    }

    /// Upserts `events` and deletes the org's other rows in one save.
    public func reconcileAll(_ events: [Event], orgId: String) async throws {
        try await self.controller.perform { context in
            try PersistenceController.upsertAll(
                events.filter { $0.orgId == orgId },
                entityName: "CDEvent",
                in: context,
                key: \.id,
                orgId: \.orgId,
                apply: { event, entity in try Self.apply(event, to: entity) }
            )
            try PersistenceController.deleteRows(
                of: orgId,
                entityName: "CDEvent",
                keeping: Set(events.map(\.id)),
                in: context
            )
        }
    }

    // MARK: - Lookup

    /// Returns the stored event with the given ID in the organization, if any.
    public func find(id: String, orgId: String) async throws -> Event? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(id: id, orgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    /// Returns all events of the organization, sorted by start ascending.
    public func all(forOrgId orgId: String) async throws -> [Event] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDEvent")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            request.sortDescriptors = [
                NSSortDescriptor(key: "start", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns events overlapping the date range, sorted by start ascending.
    public func inRange(
        _ range: ClosedRange<Date>,
        orgId: String
    ) async throws -> [Event] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDEvent")
            // Overlap: end >= range.lower AND start <= range.upper
            request.predicate = NSPredicate(
                format: "orgId == %@ AND end >= %@ AND start <= %@",
                orgId,
                range.lowerBound as NSDate,
                range.upperBound as NSDate
            )
            request.sortDescriptors = [
                NSSortDescriptor(key: "start", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    /// Returns the course's events, sorted by start ascending.
    public func forCourse(_ courseId: String, orgId: String) async throws -> [Event] {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDEvent")
            request.predicate = NSPredicate(
                format: "orgId == %@ AND courseId == %@",
                orgId,
                courseId
            )
            request.sortDescriptors = [
                NSSortDescriptor(key: "start", ascending: true)
            ]
            return try context.fetch(request).map(Self.toDomain)
        }
    }

    // MARK: - Tenant cleanup

    /// Deletes all stored events of the organization.
    public func deleteAll(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDEvent")
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static func fetchRequest(id: String, orgId: String) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDEvent")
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
            forEntityName: "CDEvent",
            into: context
        )
    }

    private static func apply(_ e: Event, to entity: NSManagedObject) throws {
        entity.setValue(e.id, forKey: "id")
        entity.setValue(e.orgId, forKey: "orgId")
        entity.setValue(e.courseId, forKey: "courseId")
        entity.setValue(e.title, forKey: "title")
        entity.setValue(e.descriptionHtml, forKey: "descriptionHtml")
        entity.setValue(e.descriptionPlain, forKey: "descriptionPlain")
        entity.setValue(e.location, forKey: "location")
        try entity.setValue(self.encodeCategories(e.categories), forKey: "categoriesJson")
        entity.setValue(e.start, forKey: "start")
        entity.setValue(e.end, forKey: "end")
        entity.setValue(e.mkdate, forKey: "mkdate")
        entity.setValue(e.chdate, forKey: "chdate")
        entity.setValue(e.isCancelled, forKey: "isCancelled")
    }

    private static func toDomain(_ entity: NSManagedObject) -> Event {
        let categoriesJson = entity.value(forKey: "categoriesJson") as? String ?? "[]"
        return Event(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            courseId: entity.value(forKey: "courseId") as? String,
            title: entity.value(forKey: "title") as? String ?? "",
            descriptionHtml: entity.value(forKey: "descriptionHtml") as? String ?? "",
            descriptionPlain: entity.value(forKey: "descriptionPlain") as? String ?? "",
            location: entity.value(forKey: "location") as? String,
            categories: (try? self.decodeCategories(categoriesJson)) ?? [],
            start: entity.value(forKey: "start") as? Date ?? .distantPast,
            end: entity.value(forKey: "end") as? Date ?? .distantPast,
            mkdate: entity.value(forKey: "mkdate") as? Date ?? .distantPast,
            chdate: entity.value(forKey: "chdate") as? Date ?? .distantPast,
            isCancelled: entity.value(forKey: "isCancelled") as? Bool ?? false
        )
    }

    private static func encodeCategories(_ list: [String]) throws -> String {
        let data = try JSONEncoder().encode(list)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    private static func decodeCategories(_ json: String) throws -> [String] {
        guard let data = json.data(using: .utf8) else { return [] }
        return try JSONDecoder().decode([String].self, from: data)
    }
}
