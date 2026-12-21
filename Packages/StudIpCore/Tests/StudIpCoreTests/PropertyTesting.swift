// PropertyTesting.swift
// StudIpCoreTests
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// – Seeded generators for property and fuzz tests, without a dependency.

import Foundation
import XCTest

/// SplitMix64: tiny, fast and fully determined by its seed.
///
/// `SystemRandomNumberGenerator` would make a failing case unreproducible;
/// with a fixed seed the same inputs come back on every machine and every
/// run, so a red property test can be replayed and debugged.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        self.state &+= 0x9E37_79B9_7F4A_7C15
        var z = self.state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A random element; the collections handed in are never empty.
    mutating func pick<T>(_ options: [T]) -> T {
        options[Int.random(in: 0 ..< options.count, using: &self)]
    }

    /// `true` with probability `p`.
    mutating func chance(_ p: Double) -> Bool {
        Double.random(in: 0 ..< 1, using: &self) < p
    }

    /// `text` with every letter flipped to upper or lower case at random.
    mutating func randomCase(_ text: String) -> String {
        String(text.map { self.chance(0.5) ? Character($0.uppercased()) : Character($0.lowercased()) })
    }
}

/// Fixed seeds for every property test. Fixed on purpose: a property that
/// fails on some seed fails on every run, never as a one-off flake.
enum PropertySeeds {
    static let all: [UInt64] = [1, 2, 3, 7, 42, 1_337, 2_026, 65_537, 0xC0FFEE, 0xDEAD_BEEF]
}

extension XCTestCase {
    /// Runs `body` for `cases` generated inputs on each fixed seed and reports
    /// the seed and case number of a failure, so it can be replayed alone.
    func forAll(
        seeds: [UInt64] = PropertySeeds.all,
        cases: Int,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: (inout SeededGenerator, _ label: String) throws -> Void
    ) rethrows {
        for seed in seeds {
            var rng = SeededGenerator(seed: seed)
            for index in 0 ..< cases {
                try body(&rng, "seed=\(seed) case=\(index)")
            }
        }
    }

    /// Wall-clock seconds of the fastest of `repeats` runs; the minimum is
    /// the least noisy estimate on a shared CI machine.
    func fastestRun(repeats: Int = 3, _ work: () -> Void) -> TimeInterval {
        var best = TimeInterval.infinity
        for _ in 0 ..< repeats {
            let start = Date()
            work()
            best = min(best, Date().timeIntervalSince(start))
        }
        return best
    }
}
