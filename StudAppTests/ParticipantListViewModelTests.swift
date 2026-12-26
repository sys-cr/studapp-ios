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
        let student = String(localized: "feat.courses.participants.role.autor")
        let rows = self.csv(members)?.components(separatedBy: "\r\n").dropFirst()
        XCTAssertEqual(
            rows.map(Array.init),
            ["'=1+1,\(student),", "'+49,\(student),", "'-x,\(student),", "'@sum,\(student),", "'\tx,\(student),"]
        )
    }

    func test_csv_quotesCommasQuotesAndLineBreaks() {
        let members = [
            CourseMember(id: "1", name: "Beispiel, Ada", permission: "dozent", email: "ada@example.org"),
            CourseMember(id: "2", name: "Bo \"Bob\"\nTest", permission: "tutor")
        ]
        let role = String(localized: "feat.courses.participants.csv.role")
        let email = String(localized: "feat.courses.participants.csv.email")
        let lecturer = String(localized: "feat.courses.participants.role.dozent")
        let tutor = String(localized: "feat.courses.participants.role.tutor")
        XCTAssertEqual(
            self.csv(members),
            "Name,\(role),\(email)\r\n\"Beispiel, Ada\",\(lecturer),ada@example.org\r\n"
                + "\"Bo \"\"Bob\"\"\nTest\",\(tutor),"
        )
    }

    /// CR and LF in a row are one character to Swift.
    func test_csv_aCarriageReturnWithLineFeed_startsNoRowOfItsOwn() throws {
        let members = ["Ada\r\n=1+1", "\r\n=1+1"].map { CourseMember(id: $0, name: $0, permission: "autor") }
        let text = try XCTUnwrap(self.csv(members))
        XCTAssertTrue(text.contains("\"Ada\r\n=1+1\","), text)
        XCTAssertTrue(text.contains("\"'\r\n=1+1\","), text)
    }

    /// Without the mark, spreadsheets read umlauts as two characters.
    func test_csvFile_startsWithTheByteOrderMark() throws {
        let members = [CourseMember(id: "1", name: "Jörg", permission: "autor")]
        let url = try XCTUnwrap(ParticipantListViewModel(state: .loaded(members)).csvFileURL())
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(try Data(contentsOf: url).prefix(3), Data([0xEF, 0xBB, 0xBF]))
    }

    func test_csv_isMissingWithoutMembers() {
        XCTAssertNil(self.csv([]))
        XCTAssertNil(ParticipantListViewModel(state: .loading).csvText())
    }
}
