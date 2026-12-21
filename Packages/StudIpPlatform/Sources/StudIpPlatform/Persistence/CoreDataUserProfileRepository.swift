//
// CoreDataUserProfileRepository.swift
// StudIpPlatform / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementation of the UserProfileRepository protocol
// (schema v2, entity `CDUserProfile`).
//
// One record per `orgId` (uniqueness constraint in the schema). PII fields
// (`email`, names) are protected from iCloud backup via app-wide
// backup exclusion; the file itself is sandbox-isolated.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data implementation of UserProfileRepository with one profile per organization.
public actor CoreDataUserProfileRepository: UserProfileRepository {
    private let controller: PersistenceController

    /// Creates a repository on top of the given persistence controller.
    public init(controller: PersistenceController) {
        self.controller = controller
    }

    // MARK: - Upsert

    /// Inserts or updates the profile of its organization.
    public func upsert(_ profile: UserProfile) async throws {
        try await self.controller.perform { context in
            let entity = try Self.findOrCreate(forOrgId: profile.orgId, in: context)
            Self.apply(profile, to: entity)
        }
    }

    // MARK: - Lookup

    /// Returns the cached profile of the organization, if any.
    public func find(forOrgId orgId: String) async throws -> UserProfile? {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(forOrgId: orgId)
            return try context.fetch(request).first.map(Self.toDomain)
        }
    }

    // MARK: - Tenant cleanup

    /// Deletes the cached profile of the organization.
    public func delete(forOrgId orgId: String) async throws {
        try await self.controller.perform { context in
            let request = Self.fetchRequest(forOrgId: orgId)
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Mapping

    private static func fetchRequest(
        forOrgId orgId: String
    ) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDUserProfile")
        request.predicate = NSPredicate(format: "orgId == %@", orgId)
        request.fetchLimit = 1
        return request
    }

    private static func findOrCreate(
        forOrgId orgId: String,
        in context: NSManagedObjectContext
    ) throws -> NSManagedObject {
        if let existing = try context.fetch(fetchRequest(forOrgId: orgId)).first {
            return existing
        }
        return NSEntityDescription.insertNewObject(
            forEntityName: "CDUserProfile",
            into: context
        )
    }

    private static func apply(_ profile: UserProfile, to entity: NSManagedObject) {
        entity.setValue(profile.id, forKey: "id")
        entity.setValue(profile.orgId, forKey: "orgId")
        entity.setValue(profile.username, forKey: "username")
        entity.setValue(profile.formattedName, forKey: "formattedName")
        entity.setValue(profile.givenName, forKey: "givenName")
        entity.setValue(profile.familyName, forKey: "familyName")
        entity.setValue(profile.namePrefix, forKey: "namePrefix")
        entity.setValue(profile.nameSuffix, forKey: "nameSuffix")
        entity.setValue(profile.role.rawValue, forKey: "role")
        entity.setValue(profile.email, forKey: "email")
    }

    private static func toDomain(_ entity: NSManagedObject) -> UserProfile {
        let roleRaw = entity.value(forKey: "role") as? String ?? "user"
        return UserProfile(
            id: entity.value(forKey: "id") as? String ?? "",
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            username: entity.value(forKey: "username") as? String ?? "",
            formattedName: entity.value(forKey: "formattedName") as? String ?? "",
            givenName: entity.value(forKey: "givenName") as? String ?? "",
            familyName: entity.value(forKey: "familyName") as? String ?? "",
            namePrefix: entity.value(forKey: "namePrefix") as? String,
            nameSuffix: entity.value(forKey: "nameSuffix") as? String,
            role: GlobalRole.from(rawPermission: roleRaw),
            email: entity.value(forKey: "email") as? String
        )
    }
}
