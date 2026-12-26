//
//  ParticipantListViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class ParticipantListViewModelTests: XCTestCase {
    private func csv(_ members: [CourseMember]) -> String? {
        ParticipantListViewModel(state: .loaded(members)).csvText()
    }

    /// Names come from other people; a spreadsheet must not run them.
    func test_csv_takesTheFormulaOutOfAName() {
        let members = ["=1+1", "+49", "-x", "@sum", "\tx"].map {
            CourseMember(id: $0, name: $0, permission: "autor")
        }
        let rows = self.csv(members)?.components(separatedBy: "\r\n").dropFirst()
        XCTAssertEqual(
            rows.map(Array.init),
            ["'=1+1,autor,", "'+49,autor,", "'-x,autor,", "'@sum,autor,", "'\tx,autor,"]
        )
    }

    func test_csv_quotesCommasQuotesAndLineBreaks() {
        let members = [
            CourseMember(id: "1", name: "Beispiel, Ada", permission: "dozent", email: "ada@example.org"),
            CourseMember(id: "2", name: "Bo \"Bob\"\nTest", permission: "tutor")
        ]
        XCTAssertEqual(
            self.csv(members),
            "Name,Role,Email\r\n\"Beispiel, Ada\",dozent,ada@example.org\r\n\"Bo \"\"Bob\"\"\nTest\",tutor,"
        )
    }

    func test_csv_isMissingWithoutMembers() {
        XCTAssertNil(self.csv([]))
        XCTAssertNil(ParticipantListViewModel(state: .loading).csvText())
    }
}
