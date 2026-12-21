//
//  SpotlightIndexerClearingTests.swift
//  StudIpPlatformTests / Spotlight
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Clearing reaches every index the app ever wrote to. The app indexes into
//  its own protected index; items an earlier build put into the system
//  default index must still disappear at sign-out. Recording indexes stand
//  in for CoreSpotlight, so the host's Spotlight index stays untouched.
//

import CoreSpotlight
@testable import StudIpCore
@testable import StudIpPlatform
import XCTest

final class SpotlightIndexerClearingTests: XCTestCase {
    func test_deleteAll_clearsFormerIndexesToo() async {
        let current = DomainRecordingIndex(name: "probe.current")
        let former = DomainRecordingIndex(name: "probe.former")
        former.seed(domains: SpotlightCategory.allCases.map(\.domainIdentifier))
        let indexer = SpotlightIndexer(index: current, formerIndexes: [former])

        await indexer.indexCourses([Course(id: "c-1", orgId: "org", title: "Analysis")])
        await indexer.deleteAll()

        XCTAssertTrue(current.liveDomains.isEmpty)
        XCTAssertTrue(former.liveDomains.isEmpty, "items of the former index survive the sign-out")
    }

    func test_indexing_writesOnlyToTheCurrentIndex() async {
        let current = DomainRecordingIndex(name: "probe.current")
        let former = DomainRecordingIndex(name: "probe.former")
        let indexer = SpotlightIndexer(index: current, formerIndexes: [former])

        await indexer.indexCourses([Course(id: "c-1", orgId: "org", title: "Analysis")])

        XCTAssertEqual(current.liveDomains, [SpotlightCategory.course.domainIdentifier])
        XCTAssertTrue(former.liveDomains.isEmpty)
    }
}

/// Keeps the domains that currently hold items instead of touching Spotlight.
private final class DomainRecordingIndex: CSSearchableIndex, @unchecked Sendable {
    private let lock = NSLock()
    private var domains: Set<String> = []

    var liveDomains: Set<String> {
        self.lock.withLock { self.domains }
    }

    func seed(domains: [String]) {
        self.lock.withLock { self.domains.formUnion(domains) }
    }

    override func indexSearchableItems(_ items: [CSSearchableItem], completionHandler: ((Error?) -> Void)? = nil) {
        self.lock.withLock {
            for item in items {
                if let domain = item.domainIdentifier { self.domains.insert(domain) }
            }
        }
        completionHandler?(nil)
    }

    override func deleteSearchableItems(
        withDomainIdentifiers domainIdentifiers: [String],
        completionHandler: ((Error?) -> Void)? = nil
    ) {
        self.lock.withLock { self.domains.subtract(domainIdentifiers) }
        completionHandler?(nil)
    }

    override func deleteAllSearchableItems(completionHandler: ((Error?) -> Void)? = nil) {
        self.lock.withLock { self.domains.removeAll() }
        completionHandler?(nil)
    }
}
