//
//  ServerProblemReporterTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The notice for a failed app call: one at a time, the same one at most
//  every 15 minutes, never for an ended session, and complete enough to
//  copy or mail.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class ServerProblemReporterTests: XCTestCase {
    private static let problem = JsonApiServerProblem(status: 500, code: "app-connect-x", reference: "a1b2c3d4e5")

    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private let clock = Clock()
    private let epoch = SessionEpoch()

    private func makeReporter() -> ServerProblemReporter {
        ServerProblemReporter(sessionEpoch: self.epoch, now: { [clock] in clock.now })
    }

    func test_oneNoticeAtATime() {
        let reporter = self.makeReporter()
        reporter.report(Self.problem, epoch: self.epoch.current)
        reporter.report(JsonApiServerProblem(status: 501, code: nil, reference: nil), epoch: self.epoch.current)
        XCTAssertEqual(reporter.current, Self.problem)

        // Dropped, not shown: it may still appear once the first is gone.
        reporter.dismiss()
        reporter.report(JsonApiServerProblem(status: 501, code: nil, reference: nil), epoch: self.epoch.current)
        XCTAssertEqual(reporter.current?.status, 501)
    }

    func test_sameStatusAndCode_staysQuietFor15Minutes() {
        let reporter = self.makeReporter()
        reporter.report(Self.problem, epoch: self.epoch.current)
        reporter.dismiss()

        self.clock.now += 15 * 60 - 1
        reporter.report(
            JsonApiServerProblem(status: 500, code: "app-connect-x", reference: "ffffffffff"),
            epoch: self.epoch.current
        )
        XCTAssertNil(reporter.current, "another reference is the same problem")
        reporter.report(JsonApiServerProblem(status: 500, code: nil, reference: nil), epoch: self.epoch.current)
        XCTAssertNotNil(reporter.current, "another code is another problem")
        reporter.dismiss()

        self.clock.now += 1
        reporter.report(Self.problem, epoch: self.epoch.current)
        XCTAssertEqual(reporter.current, Self.problem)
    }

    func test_endedSession_andSignOut_leaveNothing() {
        let reporter = self.makeReporter()
        let old = self.epoch.current
        reporter.report(Self.problem, epoch: old)
        self.epoch.advance()
        reporter.reset()
        XCTAssertNil(reporter.current)

        reporter.report(Self.problem, epoch: old)
        XCTAssertNil(reporter.current, "a late answer of the previous session")
        reporter.report(Self.problem, epoch: self.epoch.current)
        XCTAssertNotNil(reporter.current, "the next account starts without the quiet period")
    }

    func test_details_andMail_carryStatusCodeAndReference() throws {
        let details = ServerProblemReporter.details(of: Self.problem)
        for part in ["500", "app-connect-x", "a1b2c3d4e5"] {
            XCTAssertTrue(details.contains(part), part)
        }
        XCTAssertTrue(ServerProblemReporter.message(for: Self.problem).contains(details))
        XCTAssertEqual(
            ServerProblemReporter.details(of: JsonApiServerProblem(status: 500, code: nil, reference: nil))
                .split(separator: "\n").count,
            1
        )

        let url = try XCTUnwrap(ServerProblemReporter.mailtoURL(to: "elearning@uni.example", about: Self.problem))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "elearning@uni.example")
        let body = try XCTUnwrap(components.queryItems?.first { $0.name == "body" }?.value)
        XCTAssertTrue(body.contains(details))
    }
}
