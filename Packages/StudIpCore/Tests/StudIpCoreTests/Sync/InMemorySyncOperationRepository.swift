//
//  InMemorySyncOperationRepository.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore

/// Dictionary-backed sync-operation store for sync service tests.
actor InMemorySyncOperationRepository: SyncOperationRepository {
    private var storage: [String: SyncOperation] = [:]

    private func key(_ orgId: String, _ resource: SyncResource) -> String {
        "\(orgId)|\(resource.rawValue)"
    }

    func find(orgId: String, resource: SyncResource) async throws -> SyncOperation? {
        self.storage[self.key(orgId, resource)]
    }

    func all(forOrgId orgId: String) async throws -> [SyncOperation] {
        self.storage.values.filter { $0.orgId == orgId }.sorted { $0.resource.rawValue < $1.resource.rawValue }
    }

    func upsert(_ operation: SyncOperation) async throws {
        self.storage[self.key(operation.orgId, operation.resource)] = operation
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.storage = self.storage.filter { $0.value.orgId != orgId }
    }
}
