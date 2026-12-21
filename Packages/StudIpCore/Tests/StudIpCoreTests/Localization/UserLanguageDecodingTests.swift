//
//  UserLanguageDecodingTests.swift
//  StudIpCoreTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class UserLanguageDecodingTests: StudIpTestCase {
    func test_theLanguageIsRead() throws {
        let json = #"{"data":{"language":"en_GB","source":"profile"}}"#
        XCTAssertEqual(try JsonApiClient.decodeUserLanguage(from: Data(json.utf8)), "en_GB")
    }

    func test_anAnswerWithoutLanguageIsAnError() {
        for json in [#"{"data":{}}"#, #"{"data":{"language":""}}"#, "[]"] {
            XCTAssertThrowsError(try JsonApiClient.decodeUserLanguage(from: Data(json.utf8)), json)
        }
    }
}
