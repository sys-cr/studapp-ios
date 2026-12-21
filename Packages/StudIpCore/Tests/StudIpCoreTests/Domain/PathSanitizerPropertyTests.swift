// PathSanitizerPropertyTests.swift
// StudIpCoreTests / Domain
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Seeded properties for server-supplied file and folder names: whatever
// Stud.IP sends, the result is one safe path component a filesystem
// accepts – no separator, no traversal, no control character, at most
// 255 UTF-8 bytes, the extension kept – and sanitizing it again changes
// nothing.

@testable import StudIpCore
import XCTest

final class PathSanitizerPropertyTests: StudIpTestCase {
    func test_property_resultIsOneSafeComponent() {
        self.forAll(cases: 200) { rng, label in
            let raw = self.randomName(using: &rng)
            let safe = PathSanitizer.sanitizeName(raw)

            XCTAssertFalse(safe.isEmpty, label)
            XCTAssertNotEqual(safe, ".", label)
            XCTAssertNotEqual(safe, "..", label)
            XCTAssertFalse(safe.contains(".."), "\(label): \(safe)")
            XCTAssertFalse(safe.contains("/"), label)
            XCTAssertFalse(safe.contains("\\"), label)
            XCTAssertFalse(
                safe.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F },
                "\(label): control character in \(safe.debugDescription)"
            )
            XCTAssertLessThanOrEqual(safe.utf8.count, PathSanitizer.maxNameBytes, label)
            XCTAssertEqual(
                PathSanitizer.sanitizeName(safe),
                safe,
                "\(label): not idempotent for \(raw.debugDescription)"
            )
        }
    }

    /// A long name keeps its extension, so the file still opens in the
    /// right app after the cut.
    func test_property_longNamesKeepTheirExtension() {
        self.forAll(cases: 60) { rng, label in
            let ext = rng.pick([".pdf", ".docx", ".tar", ".jpeg"])
            let base = String(repeating: rng.pick(["a", "ä", "漢", "🎓", "👩‍💻", "x y"]), count: Int.random(
                in: 100 ... 400,
                using: &rng
            ))
            let safe = PathSanitizer.sanitizeName(base + ext)

            XCTAssertTrue(safe.hasSuffix(ext), "\(label): \(safe.suffix(12))")
            XCTAssertLessThanOrEqual(safe.utf8.count, PathSanitizer.maxNameBytes, label)
            XCTAssertTrue(base.hasPrefix(String(safe.dropLast(ext.count))), "\(label): the cut split a character")
        }
    }

    func test_examples() {
        XCTAssertEqual(PathSanitizer.sanitizeName("a\u{7F}b.txt"), "a_b.txt")
        XCTAssertEqual(PathSanitizer.sanitizeName("zeile\neins.pdf"), "zeile_eins.pdf")
        let long = String(repeating: "ä", count: 200) + ".pdf"
        let safe = PathSanitizer.sanitizeName(long)
        XCTAssertEqual(safe, String(repeating: "ä", count: 125) + ".pdf")
        XCTAssertEqual(safe.utf8.count, 254)
    }

    private func randomName(using rng: inout SeededGenerator) -> String {
        let pieces = [
            "a", "Z", "ä", "漢", "🎓", "👩‍💻", ".", "..", "/", "\\", "\0", "\u{7F}", "\n", "\t", "\r", " ",
            "\u{1B}", "report", ".pdf", ".tar.gz", "../", "..\\", String(repeating: "x", count: 120),
            String(repeating: "ß", count: 90)
        ]
        var name = ""
        for _ in 0 ..< Int.random(in: 0 ... 12, using: &rng) {
            name += rng.pick(pieces)
        }
        return name
    }
}
