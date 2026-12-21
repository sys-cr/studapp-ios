//
//  StudAppTLSPolicyTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Transport-security policy: TLS 1.2 minimum, TLS 1.3 preferred, no
//  pinning delegate beyond the redirect guard.
//

@testable import StudIpCore
import XCTest

#if !canImport(FoundationNetworking)
    import Security

    final class StudAppTLSPolicyTests: StudIpTestCase {
        func test_policy_isTLS12MinimumAndTLS13Maximum() {
            XCTAssertEqual(StudAppTLSPolicy.minimumVersion, .TLSv12)
            XCTAssertEqual(StudAppTLSPolicy.maximumVersion, .TLSv13)
        }

        func test_hardenedSession_acceptsTLS12AndPrefersTLS13() {
            let configuration = URLSession.studAppHardened.configuration
            XCTAssertEqual(configuration.tlsMinimumSupportedProtocolVersion, .TLSv12)
            XCTAssertEqual(configuration.tlsMaximumSupportedProtocolVersion, .TLSv13)
        }

        func test_apply_setsRangeOnFreshConfiguration() {
            let configuration = URLSessionConfiguration.ephemeral
            StudAppTLSPolicy.apply(to: configuration)
            XCTAssertEqual(configuration.tlsMinimumSupportedProtocolVersion, .TLSv12)
            XCTAssertEqual(configuration.tlsMaximumSupportedProtocolVersion, .TLSv13)
        }

        func test_isBelowPreferred_flagsOnlyTLS12() {
            XCTAssertTrue(StudAppTLSPolicy.isBelowPreferred(.TLSv12))
            XCTAssertFalse(StudAppTLSPolicy.isBelowPreferred(.TLSv13))
            XCTAssertFalse(StudAppTLSPolicy.isBelowPreferred(nil))
        }

        /// No pinning: the only delegate is the cross-origin redirect guard.
        func test_hardenedSession_hasNoPinningDelegate() {
            XCTAssertTrue(URLSession.studAppHardened.delegate is CrossOriginRedirectGuard)
        }
    }
#endif
