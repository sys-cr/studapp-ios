// HtmlBodySanitizerPropertyTests.swift
// StudIpCoreTests / Sanitization
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Seeded fuzzing of ``HtmlBodySanitizer``. The example tests pin known
// payloads; these generate thousands of nested, split and obfuscated ones
// and check three properties on every output:
//   1. Fixpoint – sanitizing twice changes nothing.
//   2. Nothing dangerous survives, judged by ``BrowserTokenOracle``, a
//      small tokenizer written the way a browser reads a tag, not the way
//      the sanitizer's regexes do. Two implementations of the same rule
//      catch each other's blind spots.
//   3. Runtime grows roughly linearly on hostile input.

@testable import StudIpCore
import XCTest

final class HtmlBodySanitizerPropertyTests: StudIpTestCase {
    // MARK: - Properties

    func test_property_sanitizeIsAFixpoint() {
        self.forAll(cases: 150) { rng, label in
            let input = HtmlFuzzer.document(using: &rng)
            let once = HtmlBodySanitizer.sanitize(input)
            let twice = HtmlBodySanitizer.sanitize(once)
            XCTAssertEqual(once, twice, "\(label) input=\(input.debugDescription)")
        }
    }

    func test_property_noDangerousConstructSurvives() {
        self.forAll(cases: 150) { rng, label in
            let input = HtmlFuzzer.document(using: &rng)
            let output = HtmlBodySanitizer.sanitize(input)
            let findings = BrowserTokenOracle.violations(in: output)
            XCTAssertEqual(
                findings,
                [],
                "\(label)\ninput=\(input.debugDescription)\noutput=\(output.debugDescription)"
            )
        }
    }

    /// The property checker itself must see what it is meant to see, or the
    /// property above passes vacuously.
    func test_oracle_detectsEveryKnownVectorInRawInput() {
        let vectors = [
            "<script>alert(1)</script>",
            "<SCRIPT src=x",
            "<img src=x onerror=alert(1)>",
            #"<img alt="a"onerror="x()">"#,
            "<a href=\"java&#115;cript:alert(1)\">x</a>",
            "<a href=\"java\tscript:alert(1)\">x</a>",
            "<a href='javascript&colon;alert(1)'>x</a>",
            "<iframe src=\"DATA:text/html,<b>\">",
            "<meta http-equiv=refresh content=0>"
        ]
        for vector in vectors {
            XCTAssertNotEqual(BrowserTokenOracle.violations(in: vector), [], vector)
        }
        XCTAssertEqual(BrowserTokenOracle.violations(in: #"<p class="x">online=ja <a href="https://a.example">"#), [])
    }

    /// The bypasses the fuzzer found; `sanitize` must neutralise each
    /// one rather than pass it through unchanged.
    func test_sanitize_neutralizesTheBypassesTheFuzzerFound() {
        let bypasses = [
            // `[^<>]*>` never reached the `>` past a stray `<`, but a browser
            // reads `<p` as one more attribute name and runs the script.
            "<script src=//evil.example/x.js <p>",
            // An unclosed opener at the very end is closed by the `>` of
            // whatever markup the body is embedded in.
            "<iframe src=https://evil.example",
            // No whitespace after a quoted value still starts a new attribute.
            #"<img src="x"onerror="alert(1)">"#,
            // Entities and tab/newline are decoded before the URL scheme is read.
            "<a href=\"java&#115;cript:alert(1)\">x</a>",
            "<a href=\"&#x6A;avascript:alert(1)\">x</a>",
            "<a href=\"java\tscript:alert(1)\">x</a>",
            "<a href=\"java&#10;script:alert(1)\">x</a>",
            "<a href=\"javascript&colon;alert(1)\">x</a>",
            "<a href=\"data&colon;text/html,x\">x</a>"
        ]
        for bypass in bypasses {
            let output = HtmlBodySanitizer.sanitize(bypass)
            XCTAssertEqual(BrowserTokenOracle.violations(in: output), [], "\(bypass) → \(output)")
        }
    }

    // MARK: - Runtime budget

    /// Every hostile family at size n and 4n: linear work grows ~4x,
    /// quadratic ~16x. The bound leaves room for machine noise; tiny
    /// absolute timings are not compared at all.
    func test_property_runtimeGrowsRoughlyLinearly() {
        let families: [(String, String)] = [
            ("angles", "<"),
            ("open quote", "<a title=\""),
            ("open script", "<script"),
            ("open style tag", "<style>"),
            ("event prefix", "<img src=x onerror"),
            ("scheme", "java&#115;cript"),
            ("ampersand hash", "&#"),
            ("closing tags", "</script>")
        ]
        let small = 16 * 1_024
        for (name, unit) in families {
            let smallInput = String(repeating: unit, count: small / unit.count)
            let largeInput = String(repeating: unit, count: 4 * small / unit.count)
            let smallTime = self.fastestRun { _ = HtmlBodySanitizer.sanitize(smallInput) }
            let largeTime = self.fastestRun { _ = HtmlBodySanitizer.sanitize(largeInput) }
            XCTAssertLessThan(largeTime, 2, "\(name): \(largeTime)s for 64 KB")
            if largeTime > 0.05 {
                XCTAssertLessThan(largeTime / max(smallTime, 0.001), 10, "\(name): \(smallTime)s → \(largeTime)s")
            }
        }
    }

    /// The longest body the sanitizer accepts, made of the worst family,
    /// still finishes inside a background-task budget.
    func test_property_worstCaseAtTheInputCapStaysInBudget() {
        var rng = SeededGenerator(seed: 99)
        var input = ""
        while input.count < HtmlBodySanitizer.maxInputLength {
            input += HtmlFuzzer.fragment(using: &rng, depth: 0)
        }
        let seconds = self.fastestRun(repeats: 1) { _ = HtmlBodySanitizer.sanitize(input) }
        XCTAssertLessThan(seconds, 10)
    }
}

// MARK: - Generator

/// Builds random HTML from benign markup, dangerous tags, event
/// attributes and obfuscated URL schemes, and nests fragments inside each
/// other so a removal can glue the remainder into something new.
enum HtmlFuzzer {
    static let dangerousTags = [
        "script", "style", "iframe", "object", "embed", "form", "meta",
        "link", "base", "noscript", "applet", "frame", "frameset"
    ]

    static func document(using rng: inout SeededGenerator) -> String {
        let count = Int.random(in: 1 ... 10, using: &rng)
        return (0 ..< count).map { _ in self.fragment(using: &rng, depth: 0) }.joined()
    }

    static func fragment(using rng: inout SeededGenerator, depth: Int) -> String {
        let base: String = switch Int.random(in: 0 ..< 5, using: &rng) {
        case 0: self.benign(using: &rng)
        case 1: self.dangerousTag(using: &rng)
        case 2, 3: self.tagWithAttributes(using: &rng)
        default: self.link(using: &rng)
        }
        // Split the fragment and put another one into the cut: removing the
        // inner part must not reassemble the outer one.
        guard depth < 2, base.count > 1, rng.chance(0.3) else { return base }
        let cut = Int.random(in: 1 ..< base.count, using: &rng)
        let index = base.index(base.startIndex, offsetBy: cut)
        return String(base[..<index]) + self.fragment(using: &rng, depth: depth + 1) + String(base[index...])
    }

    private static func benign(using rng: inout SeededGenerator) -> String {
        rng.pick([
            "Hallo ", "<p>", "</p>", "<strong>fett</strong>", "<br/>", "&amp;", "&lt;", "&#39;",
            "Termine: online=ja", ">", "<", "\"", "'", "=", " ", "\n", "<!-- c -->",
            "<ul><li>eins</li></ul>", "Straße & Weg"
        ])
    }

    private static func dangerousTag(using rng: inout SeededGenerator) -> String {
        let tag = rng.randomCase(rng.pick(self.dangerousTags))
        let open = rng.pick([
            "<\(tag)>", "<\(tag) src=x>", "< \(tag) >", "<\(tag)/>", "<\(tag)", "<\(tag)\n", "<\(tag) a=\"<\">"
        ])
        let body = rng.pick(["", "alert(1)", "<p>x</p>", "body{}"])
        let close = rng.pick(["</\(tag)>", "</ \(tag) >", "", "</\(tag)"])
        return open + body + close
    }

    private static func tagWithAttributes(using rng: inout SeededGenerator) -> String {
        let name = rng.randomCase(rng.pick(["img", "a", "div", "svg", "p", "body", "input"]))
        var tag = "<\(name)"
        var lastWasQuoted = false
        for _ in 0 ..< Int.random(in: 1 ... 4, using: &rng) {
            // A quoted value may be followed directly by the next attribute.
            let separators = lastWasQuoted ? [" ", "/", "\t", "\n", ""] : [" ", "/", "\t", "\n"]
            tag += rng.pick(separators)
            let attribute = self.attribute(using: &rng)
            tag += attribute
            lastWasQuoted = attribute.hasSuffix("\"") || attribute.hasSuffix("'")
        }
        return tag + rng.pick([">", "/>", "", " >"])
    }

    private static func attribute(using rng: inout SeededGenerator) -> String {
        switch Int.random(in: 0 ..< 6, using: &rng) {
        case 0:
            return rng.pick(["src=\"x\"", "title='a>b'", "alt=x", "class=\"c\"", "title=\"a<b\""])
        case 1, 2:
            let event = rng.randomCase(rng.pick(["onerror", "onload", "onclick", "onmouseover", "onfocus"]))
            let equals = rng.pick(["=", " = ", "=\n"])
            return event + equals + rng.pick(["alert(1)", "\"alert(1)\"", "'alert(1)'"])
        case 3:
            return rng.pick(["href", "src", "action", "formaction"]) + "=" + self.quoted(self.scheme(using: &rng), &rng)
        case 4:
            // Now and then longer than 2 KB inside quotes, past any length cap.
            let length = rng.chance(0.1) ? Int.random(in: 2_049 ... 2_600, using: &rng) : Int.random(
                in: 1 ... 300,
                using: &rng
            )
            return "title=\"" + String(repeating: "x", count: length) + "\""
        default:
            return "data-x=\(rng.pick(["1", "\"on\"", "onerror"]))"
        }
    }

    private static func link(using rng: inout SeededGenerator) -> String {
        "<a href=" + self.quoted(self.scheme(using: &rng), &rng) + ">x</a>"
    }

    private static func quoted(_ value: String, _ rng: inout SeededGenerator) -> String {
        switch Int.random(in: 0 ..< 3, using: &rng) {
        case 0: "\"\(value)\""
        case 1: "'\(value)'"
        default: value.contains(" ") ? "\"\(value)\"" : value
        }
    }

    private static func scheme(using rng: inout SeededGenerator) -> String {
        let payload = rng.pick([
            "javascript:alert(1)", "JaVaScRiPt:alert(1)", "javascript :alert(1)", " javascript:x",
            "java\tscript:x", "java\nscript:x", "java&#115;cript:x", "&#106;avascript:x",
            "&#x6A;avascript:x", "&#X6a;avascript:x", "javascript&colon;x", "javascript&#58;x",
            "java&#x09;script:x", "java&#10;script:x", "&#0000106avascript:x",
            "data:text/html,<b>", "DATA:TEXT/HTML;base64,PGI+", "data&colon;text/html,x",
            "data:text&#47;html,x",
            "https://uni.example/a", "mailto:x@uni.example", "/relative", "#anchor"
        ])
        return rng.chance(0.1) ? rng.randomCase(payload) : payload
    }
}

// MARK: - Oracle

/// Reads HTML the way a browser tokenizer does and lists every construct
/// that could run script or leave the page: a dangerous element (open or
/// close tag, closed or left open at the end), an `on*` handler attribute,
/// or a `javascript:` / `data:text/html` URL after entity decoding and
/// tab/newline stripping.
enum BrowserTokenOracle {
    static func violations(in html: String) -> [String] {
        let chars = Array(html.unicodeScalars)
        var findings: [String] = []
        var i = 0
        while i < chars.count {
            guard chars[i] == "<", i + 1 < chars.count else {
                i += 1
                continue
            }
            var j = i + 1
            if chars[j] == "/" { j += 1 }
            guard j < chars.count, chars[j].properties.isAlphabetic else {
                i += 1
                continue
            }
            let nameStart = j
            while j < chars.count, self.isNameCharacter(chars[j]) {
                j += 1
            }
            let name = String(String.UnicodeScalarView(chars[nameStart ..< j])).lowercased()
            if HtmlFuzzer.dangerousTags.contains(name) {
                findings.append("tag <\(name)>")
            }
            i = self.readAttributes(chars, from: j, into: &findings)
        }
        return findings
    }

    /// Walks the attributes of one tag; returns the index after its `>`.
    private static func readAttributes(
        _ chars: [Unicode.Scalar],
        from start: Int,
        into findings: inout [String]
    ) -> Int {
        var j = start
        while j < chars.count {
            while j < chars.count, self.isSpace(chars[j]) || chars[j] == "/" {
                j += 1
            }
            guard j < chars.count else { return j }
            if chars[j] == ">" { return j + 1 }
            let nameStart = j
            j += 1 // the first character may be `=` or a quote and still names an attribute
            while j < chars.count, self.isNameCharacter(chars[j]), chars[j] != "=" {
                j += 1
            }
            let name = String(String.UnicodeScalarView(chars[nameStart ..< j])).lowercased()
            var k = j
            while k < chars.count, self.isSpace(chars[k]) {
                k += 1
            }
            guard k < chars.count, chars[k] == "=" else {
                j = k
                continue
            }
            k += 1
            while k < chars.count, self.isSpace(chars[k]) {
                k += 1
            }
            var value: [Unicode.Scalar] = []
            if k < chars.count, chars[k] == "\"" || chars[k] == "'" {
                let quote = chars[k]
                k += 1
                while k < chars.count, chars[k] != quote {
                    value.append(chars[k])
                    k += 1
                }
                k += 1
            } else {
                while k < chars.count, self.isSpace(chars[k]) == false, chars[k] != ">" {
                    value.append(chars[k])
                    k += 1
                }
            }
            if name.hasPrefix("on"), name.count > 2 {
                findings.append("handler \(name)")
            }
            let url = self.normalizedURL(String(String.UnicodeScalarView(value)))
            if url.hasPrefix("javascript:") || url.hasPrefix("data:text/html") {
                findings.append("scheme in \(name)")
            }
            j = k
        }
        return j
    }

    /// Entities decoded, ASCII tab/newline removed, leading blanks and
    /// control characters trimmed, lowercased – what a URL parser sees.
    private static func normalizedURL(_ raw: String) -> String {
        var decoded = raw.replacingOccurrences(of: "&colon;", with: ":", options: .caseInsensitive)
            .replacingOccurrences(of: "&tab;", with: "\t", options: .caseInsensitive)
            .replacingOccurrences(of: "&newline;", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "&sol;", with: "/", options: .caseInsensitive)
        if let regex = try? NSRegularExpression(pattern: "&#(x[0-9a-f]+|[0-9]+);?", options: .caseInsensitive) {
            for match in regex.matches(in: decoded, range: NSRange(decoded.startIndex..., in: decoded)).reversed() {
                guard let whole = Range(match.range, in: decoded), let digits = Range(match.range(at: 1), in: decoded)
                else { continue }
                let token = decoded[digits].lowercased()
                let value = token.hasPrefix("x") ? UInt32(token.dropFirst(), radix: 16) : UInt32(token)
                guard let value, let scalar = Unicode.Scalar(value) else { continue }
                decoded.replaceSubrange(whole, with: String(Character(scalar)))
            }
        }
        let stripped = decoded.unicodeScalars.filter { $0 != "\t" && $0 != "\n" && $0 != "\r" }
        let trimmed = String(String.UnicodeScalarView(stripped))
            .drop { $0.unicodeScalars.allSatisfy { $0.value <= 0x20 } }
        return trimmed.lowercased().replacingOccurrences(of: " ", with: "")
    }

    private static func isSpace(_ c: Unicode.Scalar) -> Bool {
        c == " " || c == "\t" || c == "\n" || c == "\r" || c == "\u{0C}"
    }

    private static func isNameCharacter(_ c: Unicode.Scalar) -> Bool {
        self.isSpace(c) == false && c != "/" && c != ">"
    }
}
