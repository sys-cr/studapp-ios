// DeltaSyncFilterTests.swift
// StudIpCoreTests / Sync
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Pure-functional tests for ``DeltaSyncFilter`` – the delta-sync
// query-parameter helper used by every per-resource sync service
// . The helper has no I/O so testing it is a
// straight value-based comparison.

@testable import StudIpCore
import XCTest

final class DeltaSyncFilterTests: StudIpTestCase {
    // MARK: - First run (no prior stamp)

    func test_filters_returnsEmpty_whenStampIsNil() {
        let filters = DeltaSyncFilter.filters(forStamp: nil)
        XCTAssertTrue(filters.isEmpty)
    }

    // MARK: - Delta run

    func test_filters_carriesUpdatedSinceKey_whenStampPresent() {
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        let filters = DeltaSyncFilter.filters(forStamp: stamp)
        XCTAssertEqual(filters.keys.sorted(), [DeltaSyncFilter.queryKey])
    }

    func test_filters_iso8601Format_isStableAndRoundtrips() {
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        let filters = DeltaSyncFilter.filters(forStamp: stamp)
        guard let formatted = filters[DeltaSyncFilter.queryKey] else {
            XCTFail("Expected updated_since key in filters")
            return
        }
        // The formatted string must round-trip through the same
        // formatter so Stud.IP and the client agree on the wire format.
        let parsed = DeltaSyncFilter.iso8601.date(from: formatted)
        XCTAssertEqual(parsed, stamp)
    }

    // MARK: - Query-key invariant

    func test_queryKey_matchesStudIpConvention() {
        // Stud.IP 6.2 expects exactly this key in the URL
        // `filter[updated_since]=…`. Renaming it server-side without
        // bumping this constant would silently break delta sync.
        XCTAssertEqual(DeltaSyncFilter.queryKey, "updated_since")
    }
}
