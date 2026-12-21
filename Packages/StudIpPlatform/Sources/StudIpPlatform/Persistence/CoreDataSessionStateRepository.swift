//
//  CoreDataSessionStateRepository.swift
//  StudIpPlatform / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Core Data implementation of the SessionStateRepository protocol.
//
//  Actor-isolated so concurrent callers (login / lifecycle hooks /
//  RootView) do not step on each other.
//

import CoreData
import Foundation
import StudIpCore

/// Core Data implementation of SessionStateRepository holding the single active session.
public actor CoreDataSessionStateRepository: SessionStateRepository {
    private let controller: PersistenceController
    private let onAccountReplaced: (@Sendable (_ previousOrgId: String, _ newOrgId: String) async -> Void)?

    /// Creates a repository on top of the given persistence controller.
    ///
    /// - Parameters:
    ///   - controller: The persistence controller whose store is read and
    ///     written.
    ///   - onAccountReplaced: Called after a save replaced another
    ///     account's session – what that account left outside Core Data (file
    ///     cache, calendar key, the tokens of another org) goes there. The
    ///     new org is passed along: its tokens were just stored and must stay.
    public init(
        controller: PersistenceController,
        onAccountReplaced: (@Sendable (_ previousOrgId: String, _ newOrgId: String) async -> Void)? = nil
    ) {
        self.controller = controller
        self.onAccountReplaced = onAccountReplaced
    }

    // MARK: - Load / Save

    /// Returns the persisted session state, if any.
    ///
    /// Single tenant: `save` keeps one row, but a store from an older build
    /// (or a save that raced another) can hold several. The newest sign-in
    /// is the session; the others are dropped here, so an unsorted
    /// `fetchLimit 1` can never hand back an arbitrary, older account.
    public func loadCurrentSession() async throws -> SessionState? {
        try await self.controller.perform { context in
            let rows = try context.fetch(Self.newestFirst())
            for stale in rows.dropFirst() {
                context.delete(stale)
            }
            return rows.first.map(Self.toDomain)
        }
    }

    /// Saves the session state, updating the row of its organization if present.
    ///
    /// A session of another account – another org, or the same org with a
    /// different `sub` – takes that account's tenant data with it. The
    /// logout normally wipes it first, but a sign-in that follows a failed
    /// or skipped teardown would otherwise show the new user the previous
    /// user's courses, messages and files.
    public func save(_ state: SessionState) async throws {
        let replaced = try await self.controller.perform { context in
            try context.fetch(Self.newestFirst()).compactMap { row -> String? in
                guard let orgId = row.value(forKey: "orgId") as? String else { return nil }
                let sub = row.value(forKey: "subClaim") as? String
                return Self.isAnotherAccount(orgId: orgId, sub: sub, than: state) ? orgId : nil
            }
        }
        for orgId in Set(replaced) {
            try await self.controller.deleteAllData(forOrgId: orgId)
        }
        try await self.controller.perform { context in
            let entity = try Self.fetchOrCreate(orgId: state.orgId, in: context)
            Self.apply(state, to: entity)
        }
        if let onAccountReplaced {
            for orgId in Set(replaced) {
                await onAccountReplaced(orgId, state.orgId)
            }
        }
    }

    /// Another org, or the same org signed in with a different `sub`. An
    /// unknown `sub` on either side (no ID token) is no evidence of a change.
    static func isAnotherAccount(orgId: String, sub: String?, than state: SessionState) -> Bool {
        if orgId != state.orgId { return true }
        guard let sub, let newSub = state.subClaim else { return false }
        return sub != newSub
    }

    /// Deletes every persisted session state.
    public func clearCurrentSession() async throws {
        try await self.controller.perform { context in
            let request = NSFetchRequest<NSManagedObject>(entityName: "CDSessionState")
            for entity in try context.fetch(request) {
                context.delete(entity)
            }
        }
    }

    // MARK: - Field updates (cold-start hooks for  / F-1b)

    /// Stores the time the app last entered the foreground.
    public func updateLastForegroundAt(_ date: Date) async throws {
        try await self.updateField { entity in
            entity.setValue(date, forKey: "lastForegroundAt")
        }
    }

    /// Stores the time the app last moved to the background.
    public func updateLastBackgroundedAt(_ date: Date) async throws {
        try await self.updateField { entity in
            entity.setValue(date, forKey: "lastBackgroundedAt")
        }
    }

    /// Stores the time the home screen was last shown in a session.
    public func updateLastSessionDidShowHomeAt(_ date: Date) async throws {
        try await self.updateField { entity in
            entity.setValue(date, forKey: "lastSessionDidShowHomeAt")
        }
    }

    private func updateField(_ apply: @Sendable @escaping (NSManagedObject) -> Void) async throws {
        try await self.controller.perform { context in
            let request = Self.newestFirst()
            request.fetchLimit = 1
            guard let entity = try context.fetch(request).first else { return }
            apply(entity)
        }
    }

    /// Every session row, the most recent sign-in first.
    private static func newestFirst() -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDSessionState")
        request.sortDescriptors = [NSSortDescriptor(key: "loggedInAt", ascending: false)]
        return request
    }

    // MARK: - Mapping

    /// Loads the existing record (single tenant in ) or creates a
    /// new one. Guarantees at most one record at a time.
    private static func fetchOrCreate(
        orgId: String,
        in context: NSManagedObjectContext
    ) throws -> NSManagedObject {
        // First delete all old sessions – single tenant.
        let request = NSFetchRequest<NSManagedObject>(entityName: "CDSessionState")
        for entity in try context.fetch(request) where (entity.value(forKey: "orgId") as? String) != orgId {
            context.delete(entity)
        }

        // Find an existing record for this orgId or insert a new one.
        let pickup = NSFetchRequest<NSManagedObject>(entityName: "CDSessionState")
        pickup.predicate = NSPredicate(format: "orgId == %@", orgId)
        pickup.fetchLimit = 1
        if let existing = try context.fetch(pickup).first {
            return existing
        }
        return NSEntityDescription.insertNewObject(
            forEntityName: "CDSessionState",
            into: context
        )
    }

    private static func apply(_ state: SessionState, to entity: NSManagedObject) {
        entity.setValue(state.orgId, forKey: "orgId")
        entity.setValue(state.subClaim, forKey: "subClaim")
        entity.setValue(state.loggedInAt, forKey: "loggedInAt")
        entity.setValue(state.lastForegroundAt, forKey: "lastForegroundAt")
        entity.setValue(state.lastBackgroundedAt, forKey: "lastBackgroundedAt")
        entity.setValue(state.lastSessionDidShowHomeAt, forKey: "lastSessionDidShowHomeAt")
        entity.setValue(state.orgSnapshot, forKey: "orgSnapshot")
    }

    private static func toDomain(_ entity: NSManagedObject) -> SessionState {
        SessionState(
            orgId: entity.value(forKey: "orgId") as? String ?? "",
            subClaim: entity.value(forKey: "subClaim") as? String,
            loggedInAt: entity.value(forKey: "loggedInAt") as? Date ?? .distantPast,
            lastForegroundAt: entity.value(forKey: "lastForegroundAt") as? Date ?? .distantPast,
            lastBackgroundedAt: entity.value(forKey: "lastBackgroundedAt") as? Date,
            lastSessionDidShowHomeAt: entity.value(forKey: "lastSessionDidShowHomeAt") as? Date,
            orgSnapshot: entity.value(forKey: "orgSnapshot") as? Data ?? Data()
        )
    }
}
