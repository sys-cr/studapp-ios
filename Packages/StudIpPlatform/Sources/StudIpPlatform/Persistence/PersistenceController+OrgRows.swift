//
//  PersistenceController+OrgRows.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What every repository does with rows keyed by `id` + `orgId`.
//

import CoreData
import Foundation

extension PersistenceController {
    /// Request for the one row with `id` in the organization.
    static func rowRequest(_ entityName: String, id: String, orgId: String) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: entityName)
        request.predicate = NSPredicate(format: "id == %@ AND orgId == %@", id, orgId)
        request.fetchLimit = 1
        return request
    }

    /// The row with `id` in the organization, inserted when it is missing.
    static func findOrCreate(
        _ entityName: String,
        id: String,
        orgId: String,
        in context: NSManagedObjectContext
    ) throws -> NSManagedObject {
        let request = self.rowRequest(entityName, id: id, orgId: orgId)
        if let existing = try context.fetch(request).first { return existing }
        return NSEntityDescription.insertNewObject(forEntityName: entityName, into: context)
    }

    /// Deletes every row of `entityName` that belongs to the organization.
    func deleteRows(_ entityName: String, forOrgId orgId: String) async throws {
        try await self.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: entityName)
            request.predicate = NSPredicate(format: "orgId == %@", orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }
}
