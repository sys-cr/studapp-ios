//
//  PathSanitizerTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Path-traversal protection for folder / file names.
//  Tests against typical attack patterns.
//

@testable import StudIpCore
import XCTest

final class PathSanitizerTests: StudIpTestCase {
    // MARK: - Path traversal

    func test_sanitize_replacesForwardSlashes() {
        let evil = "../../etc/passwd"

        let safe = PathSanitizer.sanitizeName(evil)

        // Core guarantee: no path separators and no `..` sequences
        // → the string cannot be read as traversal on any filesystem.
        // The exact output is secondary.
        XCTAssertFalse(safe.contains("/"))
        XCTAssertNil(
            safe.range(of: ".."),
            "Doppel-Punkt-Sequenzen müssen verschwinden"
        )
    }

    func test_sanitize_replacesBackslashes() {
        // Windows-style path traversal – unlikely on iOS (sandbox), but
        // it protects cross-platform drag & drop paths in the file
        // provider.
        let evil = "..\\..\\Windows\\System32\\drivers\\etc\\hosts"

        let safe = PathSanitizer.sanitizeName(evil)

        XCTAssertFalse(safe.contains("\\"))
    }

    func test_sanitize_removesNullBytes() {
        // C-string API truncation: `"safe\0evil.exe"` would be truncated
        // to `"safe"` in a C bridge → hash collision, spoofing.
        let evil = "harmless.pdf\0../../../malicious.exe"

        let safe = PathSanitizer.sanitizeName(evil)

        XCTAssertFalse(safe.contains("\0"))
    }

    func test_sanitize_removedCharactersLeaveNoDoubleDot() {
        for hidden in ["\0", "\u{202E}"] {
            let safe = PathSanitizer.sanitizeName("a.\(hidden).b")

            XCTAssertEqual(safe, "a_b")
            XCTAssertEqual(PathSanitizer.sanitizeName(safe), safe)
        }
    }

    func test_sanitize_noNameReadsBackwards() {
        XCTAssertEqual(PathSanitizer.sanitizeName("Rechnung\u{202E}fdp.exe"), "Rechnungfdp.exe")
        XCTAssertEqual(PathSanitizer.sanitizeName("a\u{2066}b\u{2069}\u{200F}.pdf"), "ab.pdf")
        XCTAssertEqual(PathSanitizer.sanitizeName("a\u{2028}b\u{85}c.pdf"), "a_b_c.pdf")
        XCTAssertEqual(PathSanitizer.sanitizeName("👩‍💻.pdf"), "👩‍💻.pdf", "a joined emoji stays whole")
    }

    func test_sanitize_dotAndDotDotAreNotPathTraversal() {
        // Core guarantee: neither `.` nor `..` remains as the sole output –
        // either could be read as a self/parent reference on the
        // filesystem. The exact defensive default (`_` or `unnamed`) is
        // an implementation detail.
        let dot = PathSanitizer.sanitizeName(".")
        let dotDot = PathSanitizer.sanitizeName("..")

        XCTAssertNotEqual(dot, ".")
        XCTAssertNotEqual(dotDot, "..")
        XCTAssertFalse(dot.isEmpty)
        XCTAssertFalse(dotDot.isEmpty)
    }

    // MARK: - Filesystem compatibility

    func test_sanitize_trimsLeadingTrailingDotsAndWhitespace() {
        // Windows forbids trailing dots → some macOS/iOS tools drop them
        // at the filesystem level.
        XCTAssertEqual(PathSanitizer.sanitizeName(".hidden"), "hidden")
        XCTAssertEqual(PathSanitizer.sanitizeName("trailing."), "trailing")
        XCTAssertEqual(PathSanitizer.sanitizeName("  spaced  "), "spaced")
    }

    func test_sanitize_emptyResultBecomesUnnamed() {
        // Defensive default for empty or whitespace-only input –
        // never an empty display name.
        XCTAssertEqual(PathSanitizer.sanitizeName(""), "unnamed")
        XCTAssertEqual(PathSanitizer.sanitizeName("    "), "unnamed")
        // `"..."` becomes `"_."` via the `..` replace, the trailing dot is
        // trimmed → `"_"`. Non-empty, so no fallback to `"unnamed"`.
        // Core guarantee: no filesystem-relevant special character
        // (`.`, `/`, `..`) remains.
        let dotsResult = PathSanitizer.sanitizeName("...")
        XCTAssertFalse(dotsResult.isEmpty)
        XCTAssertNotEqual(dotsResult, "...")
        XCTAssertNotEqual(dotsResult, ".")
    }

    // MARK: - Idempotency + real filenames

    func test_sanitize_isIdempotent() {
        let raw = "../skript/foliensatz.pdf"

        let once = PathSanitizer.sanitizeName(raw)
        let twice = PathSanitizer.sanitizeName(once)

        XCTAssertEqual(once, twice)
    }

    // MARK: - Byte budget

    func test_sanitize_nameOfExactlyTheLimit_staysUntouched() {
        let name = String(repeating: "a", count: PathSanitizer.maxNameBytes - 4) + ".pdf"
        XCTAssertEqual(PathSanitizer.sanitizeName(name), name)
    }

    func test_sanitize_oneByteOver_isCutAndKeepsTheExtension() {
        let name = String(repeating: "a", count: PathSanitizer.maxNameBytes - 3) + ".pdf"
        let safe = PathSanitizer.sanitizeName(name)
        XCTAssertEqual(safe.utf8.count, PathSanitizer.maxNameBytes)
        XCTAssertTrue(safe.hasSuffix(".pdf"))
    }

    /// An extension of exactly 32 bytes (dot included) is still one; one
    /// byte more and it is part of the name.
    func test_sanitize_extensionLengthBoundary() {
        let longName = String(repeating: "a", count: 300)
        let maxExt = "." + String(repeating: "e", count: 31)
        let tooLong = "." + String(repeating: "e", count: 32)
        XCTAssertTrue(PathSanitizer.sanitizeName(longName + maxExt).hasSuffix(maxExt))
        XCTAssertFalse(PathSanitizer.sanitizeName(longName + tooLong).hasSuffix(tooLong))
    }

    /// A multi-byte character that would straddle the budget is dropped
    /// whole, and one that fits exactly is kept.
    func test_sanitize_multiByteCharacterAtTheBudgetEdge() {
        // 253 ASCII bytes + "ä" (2 bytes) = 255 exactly: fits.
        let fits = String(repeating: "a", count: 253) + "ä" + "ü"
        let cut = PathSanitizer.sanitizeName(fits)
        XCTAssertEqual(cut, String(repeating: "a", count: 253) + "ä")
        XCTAssertEqual(cut.utf8.count, PathSanitizer.maxNameBytes)
        // 254 ASCII bytes + "ä" would be 256: the "ä" goes.
        let straddles = String(repeating: "a", count: 254) + "ä"
        XCTAssertEqual(PathSanitizer.sanitizeName(straddles), String(repeating: "a", count: 254))
    }

    func test_sanitize_keepsNormalFilenamesIntact() {
        // Typical Stud.IP filenames must pass through unchanged.
        XCTAssertEqual(
            PathSanitizer.sanitizeName("Vorlesung-Folien-04.pdf"),
            "Vorlesung-Folien-04.pdf"
        )
        XCTAssertEqual(
            PathSanitizer.sanitizeName("Übungsblatt 12 (Lösung).docx"),
            "Übungsblatt 12 (Lösung).docx"
        )
    }
}
