// StudIpTestCase.swift
// StudIpCoreTests
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// – Common base class for every test case in this package.

#if os(Linux)
    import Dispatch
#endif
import XCTest

/// Base class for all tests in this package; use it instead of `XCTestCase`.
///
/// On Linux, XCTest waits for each test's async tear-down in the main run
/// loop, and that run loop sometimes loses its own deadline and sleeps
/// forever (swift-corelibs-xctest issue 504, every toolchain since 5.6).
/// Posting an empty block to the main queue every 50 ms wakes it so the
/// wait re-checks. Apple platforms are unaffected and skip the timer.
class StudIpTestCase: XCTestCase {
    #if os(Linux)
        private static let runLoopWake: DispatchSourceTimer = {
            let timer = DispatchSource.makeTimerSource(queue: .global())
            timer.schedule(deadline: .now(), repeating: .milliseconds(50))
            timer.setEventHandler { DispatchQueue.main.async {} }
            timer.resume()
            return timer
        }()
    #endif

    override class func setUp() {
        super.setUp()
        #if os(Linux)
            _ = self.runLoopWake
        #endif
    }
}

/// Thrown when a test's fixture file is not in the bundle. It fails the test
/// on purpose – `XCTSkip` would keep the run green while the case it covers
/// never runs.
struct MissingFixture: Error, CustomStringConvertible {
    let name: String
    var description: String {
        "Fixture \(self.name).json fehlt – sollte unter Fixtures/ liegen"
    }
}
