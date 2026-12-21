//
//  HtmlBodySanitizer.swift
//  StudIpCore / Sanitization
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  HTML body sanitization for News + Forum + Wiki.
//
//  Defense line against XSS in HTML bodies that Stud.IP delivers via the
//  JSON:API (typically from the WYSIWYG editor – should already be filtered
//  server-side, but defense-in-depth is required).
//
//  Strategy: a single linear pass that reads the markup the way a browser
//  tokenizer does and writes every tag back out in one canonical form.
//  Structural markup (p, strong, em, a, ul, ol, li, h1..h6, br, img, …)
//  survives; removed are
//    - script / style / iframe / noscript / noembed / noframes including their
//      content (a browser reads that content as raw text up to the matching
//      end tag), and the tags object / embed / form / meta / link / base /
//      applet / frame / frameset themselves,
//    - `on*` event attributes,
//    - attribute values that carry a `javascript:`, `vbscript:` or
//      `data:text/html` URL once entities, tabs and newlines are decoded
//      the way a URL parser sees them (the value becomes `blocked:`),
//    - comments, doctype and processing instructions, and a tag left open
//      at the end (the `>` of the page the body is embedded in would
//      otherwise close it).
//
//  Why a tokenizer instead of regexes: seeded fuzzing
//  (`HtmlBodySanitizerPropertyTests`) found regex bypasses a browser does
//  not share – `<meta a="<" http-equiv=…>`, `<script src=… <p>`,
//  `<img src="x"onerror=…>`, `java&#115;cript:` – and patterns that cost
//  quadratic time. Canonical output closes the whole class: text never
//  contains a raw `<`, attribute values are always double-quoted with
//  `"`, `<` and `>` escaped, so nothing downstream can read a tag the
//  sanitizer did not write. That also makes `sanitize` a fixpoint.
//
//  The rendering site (`WKWebView`) additionally disables JS and sets
//  `Content-Security-Policy: default-src 'none'` – a second line.
//  HTML entities stay encoded in `sanitize(...)` and are decoded in
//  `plainText(...)`.
//

import Foundation

/// Filters XSS vectors from HTML bodies and provides a plain-text fallback.
///
/// Pure functions, no state. Usable from both iOS and macOS targets
/// (NSRegularExpression available on both).
public enum HtmlBodySanitizer {
    // MARK: - Public API

    /// Removes JS/scripts and dangerous attributes. Preserves allowed markup.
    ///
    /// - Parameter html: Raw HTML body as delivered by the JSON:API.
    /// - Returns: Sanitized HTML body, safe for `WKWebView` rendering.
    public static func sanitize(_ html: String) -> String {
        // The pass is linear; the cap bounds memory and rendering work – a
        // body this long is no real news text.
        let input = html.count > self.maxInputLength ? String(html.prefix(self.maxInputLength)) : html
        var rewriter = HtmlTokenRewriter(input)
        let output = rewriter.rewrite()
        // Escaping can make the output longer than the input. Cutting it
        // before a tag keeps it a fixpoint: a second call neither truncates
        // nor finds anything to change.
        guard output.count > self.maxInputLength else { return output }
        let head = output.prefix(self.maxInputLength)
        return String(head.lastIndex(of: "<").map { head[..<$0] } ?? head)
    }

    /// Plain-text fallback for VoiceOver labels, Spotlight index, push
    /// notification body, snippets in lists.
    ///
    /// 1. First sanitize (scripts out).
    /// 2. Remove all tags.
    /// 3. Collapse whitespace.
    /// 4. Decode common HTML entities.
    public static func plainText(_ html: String) -> String {
        var output = self.sanitize(html)
        // Strip tags
        // `[^<>]` rather than `[^>]`: a run of `<` without `>` then costs
        // linear instead of quadratic time.
        output = self.applyRegex(pattern: "<[^<>]+>", replacement: " ", to: output)
        // Collapse whitespace
        output = self.applyRegex(pattern: "\\s+", replacement: " ", to: output)
        output = output.trimmingCharacters(in: .whitespacesAndNewlines)
        // Decode common entities
        output = self.decodeHtmlEntities(output)
        return output
    }

    // MARK: - Internals

    /// Longest body `sanitize` looks at; the rest is cut off.
    static let maxInputLength = 256 * 1_024

    private static func applyRegex(
        pattern: String,
        replacement: String,
        to input: String
    ) -> String {
        let options: NSRegularExpression.Options = [
            .caseInsensitive,
            .dotMatchesLineSeparators
        ]
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return input
        }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(
            in: input,
            options: [],
            range: range,
            withTemplate: replacement
        )
    }

    private static func decodeHtmlEntities(_ s: String) -> String {
        var output = self.decodeNumericEntities(s)
        for (entity, character) in self.entityMap {
            output = output.replacingOccurrences(of: entity, with: character)
        }
        return output
    }

    /// `&#39;` / `&#x27;` → the code point. PHP's `htmlReady()` emits the
    /// decimal form for apostrophes, so Blubber text is full of them.
    private static func decodeNumericEntities(_ s: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "&#(x[0-9a-fA-F]{1,6}|[0-9]{1,7});") else { return s }
        var output = s
        for match in regex.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let whole = Range(match.range, in: s), let digits = Range(match.range(at: 1), in: s) else { continue }
            let token = s[digits]
            let value = token.hasPrefix("x") ? UInt32(token.dropFirst(), radix: 16) : UInt32(token)
            guard let value, let scalar = Unicode.Scalar(value) else { continue }
            output.replaceSubrange(whole, with: String(Character(scalar)))
        }
        return output
    }

    /// Most common HTML entities. A full table would be 250+ entries –
    /// for news bodies the ASCII subset + nbsp is enough.
    private static let entityMap: [(String, String)] = [
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&quot;", "\""),
        ("&#39;", "'"),
        ("&apos;", "'"),
        ("&nbsp;", " "),
        // Last, so `&amp;lt;` decodes to the text `&lt;`, not to `<`.
        ("&amp;", "&")
    ]
}
