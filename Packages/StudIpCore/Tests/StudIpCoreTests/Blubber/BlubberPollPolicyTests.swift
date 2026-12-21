// BlubberPollPolicyTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Poll intervals are server-configurable within hard bounds, and a
// failing channel backs off instead of hammering the instance.

@testable import StudIpCore
import XCTest

final class BlubberPollPolicyTests: StudIpTestCase {
    // MARK: - Intervals

    func test_defaults_areTenAndThirtySeconds() {
        XCTAssertEqual(BlubberPollIntervals.defaults.channelOpen, 10)
        XCTAssertEqual(BlubberPollIntervals.defaults.list, 30)
    }

    func test_validating_acceptsValuesInsideTheBounds() {
        let intervals = BlubberPollIntervals(validatingChannelOpen: 15, list: 120)
        XCTAssertEqual(intervals.channelOpen, 15)
        XCTAssertEqual(intervals.list, 120)
    }

    func test_validating_fallsBackPerValueWhenOutOfBoundsOrMissing() {
        let intervals = BlubberPollIntervals(validatingChannelOpen: 1, list: nil)
        XCTAssertEqual(intervals.channelOpen, BlubberPollIntervals.defaults.channelOpen)
        XCTAssertEqual(intervals.list, BlubberPollIntervals.defaults.list)
        XCTAssertEqual(BlubberPollIntervals(validatingChannelOpen: 601, list: 5).channelOpen, 10)
        XCTAssertEqual(BlubberPollIntervals(validatingChannelOpen: 601, list: 5).list, 5)
    }

    func test_intervals_comeFromTheOrganizationRecord() {
        let org = BlubberFixtures.organization(pollIntervals: OrganizationPollIntervals(
            blubberChannelSeconds: 20,
            blubberListSeconds: 90
        ))
        XCTAssertEqual(BlubberPollIntervals(for: org), BlubberPollIntervals(validatingChannelOpen: 20, list: 90))
        XCTAssertEqual(BlubberPollIntervals(for: BlubberFixtures.organization()), .defaults)
    }

    func test_organization_decodesPollIntervalsTolerantly() throws {
        var json = try XCTUnwrap(try JSONSerialization
            .jsonObject(with: JSONEncoder().encode(BlubberFixtures.organization())) as? [String: Any])
        json["pollIntervals"] = ["blubberChannelSeconds": 12, "unknownKey": true]
        let decoded = try JSONDecoder().decode(Organization.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.pollIntervals?.blubberChannelSeconds, 12)
        XCTAssertNil(decoded.pollIntervals?.blubberListSeconds)
        XCTAssertEqual(BlubberPollIntervals(for: decoded).channelOpen, 12)
    }

    // MARK: - Backoff

    func test_backoff_isBaseWithoutFailuresAndDoublesPerFailure() {
        XCTAssertEqual(BlubberPollBackoff.delay(base: 10, consecutiveFailures: 0, jitter: 0.5), 10)
        XCTAssertEqual(BlubberPollBackoff.delay(base: 10, consecutiveFailures: 1, jitter: 0.5), 20)
        XCTAssertEqual(BlubberPollBackoff.delay(base: 10, consecutiveFailures: 3, jitter: 0.5), 80)
    }

    func test_backoff_capsAtTenMinutesAndJittersTwentyPercent() {
        XCTAssertEqual(
            BlubberPollBackoff.delay(base: 30, consecutiveFailures: 10, jitter: 0.5),
            BlubberPollBackoff.maxDelay
        )
        XCTAssertEqual(BlubberPollBackoff.delay(base: 10, consecutiveFailures: 0, jitter: 0), 8, accuracy: 0.001)
        XCTAssertEqual(BlubberPollBackoff.delay(base: 10, consecutiveFailures: 0, jitter: 1), 12, accuracy: 0.001)
    }

    func test_maxBackoff_comesFromTheSiteWithinTheBounds() {
        XCTAssertEqual(BlubberPollIntervals.defaults.maxBackoff, BlubberPollBackoff.maxDelay)
        let org = BlubberFixtures.organization(pollIntervals: OrganizationPollIntervals(blubberMaxBackoffSeconds: 120))
        XCTAssertEqual(BlubberPollIntervals(for: org).maxBackoff, 120)
        XCTAssertEqual(BlubberPollIntervals(validatingChannelOpen: nil, list: nil, maxBackoff: 4).maxBackoff, 600)
        XCTAssertEqual(BlubberPollIntervals(validatingChannelOpen: nil, list: nil, maxBackoff: 601).maxBackoff, 600)
    }

    func test_backoff_capsAtTheSitesMaximum_butNeverBelowTheBase() {
        XCTAssertEqual(
            BlubberPollBackoff.delay(base: 10, consecutiveFailures: 10, jitter: 0.5, maxDelay: 120),
            120
        )
        XCTAssertEqual(
            BlubberPollBackoff.delay(base: 30, consecutiveFailures: 3, jitter: 0.5, maxDelay: 10),
            30,
            "a cap below the base interval does not poll faster than the base"
        )
    }

    // MARK: - Capability

    func test_capability_followsTheOrganizationFeatureFlag() {
        XCTAssertFalse(BlubberCapability.isEnabled(for: BlubberFixtures.organization()))
        XCTAssertTrue(BlubberCapability.isEnabled(for: BlubberFixtures.organization(features: ["courses", "blubber"])))
        XCTAssertEqual(BlubberCapability.featureKey, "blubber")
    }
}
