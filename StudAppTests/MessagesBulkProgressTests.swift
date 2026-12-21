//
//  MessagesBulkProgressTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The overlay while messages are marked as read counts the finished
//  requests, in German and English, like the Android app.
//

@testable import StudApp
import XCTest

final class MessagesBulkProgressTests: XCTestCase {
    func test_fraction_followsCompletedRequests() {
        XCTAssertEqual(MessagesViewModel.BulkProgress(completed: 0, total: 40).fraction, 0)
        XCTAssertEqual(MessagesViewModel.BulkProgress(completed: 10, total: 40).fraction, 0.25)
        XCTAssertEqual(MessagesViewModel.BulkProgress(completed: 40, total: 40).fraction, 1)
        XCTAssertEqual(MessagesViewModel.BulkProgress(completed: 0, total: 0).fraction, 0)
    }

    /// Same threshold as Android: a handful of taps never flashes the overlay.
    @MainActor
    func test_overlayOnlyForTenOrMoreMessages() {
        XCTAssertEqual(MessagesViewModel.bulkProgressThreshold, 10)
    }

    func test_title_namesDoneAndTotal_inBothLanguages() throws {
        let key = "feat.messages.bulk.progress %lld %lld"
        let german = try XCTUnwrap(Self.table("de")[key])
        let english = try XCTUnwrap(Self.table("en")[key])
        XCTAssertEqual(String(format: german, 12, 37), "12 von 37 als gelesen markiert …")
        XCTAssertEqual(String(format: english, 12, 37), "Marked 12 of 37 as read …")
    }

    private static func table(_ language: String) throws -> [String: String] {
        let bundle = Bundle(for: AppDependencies.self)
        let path = try XCTUnwrap(
            bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language)
        )
        return try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
    }
}
