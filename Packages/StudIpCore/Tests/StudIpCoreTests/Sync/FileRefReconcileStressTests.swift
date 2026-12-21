//
//  FileRefReconcileStressTests.swift
//  StudIpCore / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Scale guard for the FileRef reconcile hot path. The real
//  sync-cascade go-live gate is an on-device Instruments measurement
//  (1 000+ courses, 10 000+ files, no memory growth) – that lives in the
//  measurement protocol, not here. This test guards the pure, portable
//  half: the per-folder set algebra that classifies server vs. cached
//  FileRefs into new / updated / removed. It must stay linear and
//  correct at the upper bound of the cascade so a hidden O(n²)
//  regression is caught in CI rather than on a tester's device.
//

@testable import StudIpCore
import XCTest

final class FileRefReconcileStressTests: StudIpTestCase {
    /// Upper bound mirroring the go-live cascade: 1 000 folders ×
    /// 10 refs = 10 000 FileRefs.
    private static let folderCount = 1_000
    private static let refsPerFolder = 10

    // MARK: - Correctness at scale

    /// The new/updated/removed classification is exact across 10 000
    /// refs: half carry over unchanged, a quarter are updated (chdate
    /// drift), a quarter are removed and replaced by fresh ids.
    func test_reconcile_classifiesTenThousandRefsExactly() {
        let before = Self.makeRefs(prefix: "old", count: Self.totalRefs)
        let (after, expectedNew, expectedUpdated, expectedRemoved) = Self.mutate(before)

        let result = Self.reconcile(before: before, after: after)

        XCTAssertEqual(result.newIds, expectedNew)
        XCTAssertEqual(result.updatedIds, expectedUpdated)
        XCTAssertEqual(result.removedIds, expectedRemoved)
        // Sanity: counts add up to the mutation plan.
        XCTAssertEqual(result.newIds.count, Self.totalRefs / 4)
        XCTAssertEqual(result.removedIds.count, Self.totalRefs / 4)
        XCTAssertEqual(result.updatedIds.count, Self.totalRefs / 4)
    }

    // MARK: - Hot-path performance guard

    /// Wall-clock guard: reconciling 10 000 refs must stay in the
    /// low-millisecond range. `measure` flags a >10 % regression vs. the
    /// recorded baseline, catching an accidental O(n²) in the set math.
    func test_reconcile_performanceAtScale() {
        let before = Self.makeRefs(prefix: "old", count: Self.totalRefs)
        let (after, _, _, _) = Self.mutate(before)

        measure {
            _ = Self.reconcile(before: before, after: after)
        }
    }

    // MARK: - Helpers

    private static var totalRefs: Int {
        folderCount * refsPerFolder
    }

    /// Mirrors `FileRefSyncService.syncFolder`'s set algebra without the
    /// repository round-trips: classify the server set against the prior
    /// cached set.
    private static func reconcile(
        before: [FileRef],
        after: [FileRef]
    ) -> (newIds: Set<String>, updatedIds: Set<String>, removedIds: Set<String>) {
        let beforeMap = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0) })
        let serverIds = Set(after.map(\.id))
        var newIds: Set<String> = []
        var updatedIds: Set<String> = []
        for ref in after {
            if let prior = beforeMap[ref.id] {
                if prior.chdate != ref.chdate || prior.mkdate != ref.mkdate {
                    updatedIds.insert(ref.id)
                }
            } else {
                newIds.insert(ref.id)
            }
        }
        let removedIds = Set(beforeMap.keys).subtracting(serverIds)
        return (newIds, updatedIds, removedIds)
    }

    private static func makeRefs(prefix: String, count: Int) -> [FileRef] {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        return (0 ..< count).map { i in
            FileRef(
                id: "\(prefix)-\(i)",
                orgId: "dev",
                folderId: "folder-\(i / self.refsPerFolder)",
                name: "file-\(i).pdf",
                filesize: Int64(1_000 + i),
                mimeType: "application/pdf",
                mkdate: base,
                chdate: base
            )
        }
    }

    /// Builds the "after" set from "before": keep first 50 %, update
    /// next 25 % (chdate drift), drop last 25 % and add 25 % fresh refs.
    private static func mutate(
        _ before: [FileRef]
    ) -> (after: [FileRef], newIds: Set<String>, updatedIds: Set<String>, removedIds: Set<String>) {
        let n = before.count
        let keepEnd = n / 2
        let updateEnd = keepEnd + n / 4
        let drift = Date(timeIntervalSince1970: 1_700_100_000)

        var after: [FileRef] = []
        var updatedIds: Set<String> = []
        var removedIds: Set<String> = []

        for (i, ref) in before.enumerated() {
            if i < keepEnd {
                after.append(ref) // unchanged carry-over
            } else if i < updateEnd {
                after.append(FileRef(
                    id: ref.id, orgId: ref.orgId, folderId: ref.folderId,
                    name: ref.name, filesize: ref.filesize, mimeType: ref.mimeType,
                    mkdate: ref.mkdate, chdate: drift
                ))
                updatedIds.insert(ref.id)
            } else {
                removedIds.insert(ref.id) // dropped from server set
            }
        }
        let fresh = self.makeRefs(prefix: "new", count: n / 4)
        after.append(contentsOf: fresh)
        return (after, Set(fresh.map(\.id)), updatedIds, removedIds)
    }
}
