//
// BlubberMarkup.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Stud.IP renders Blubber text through `blubberReady()`, which wraps the
// result in `<div class="formatted-content ck-content">…</div>`. The app
// stores the unwrapped, XSS-sanitised body and never parses markup while
// scrolling.
//

import Foundation

/// Server-HTML → persisted body for Blubber threads and comments.
enum BlubberMarkup {
    /// Unwraps Stud.IP's `formatted-content` container and sanitises the
    /// remainder. Returns `nil` for an empty body.
    static func body(fromContentHtml html: String?) -> String? {
        guard let html else { return nil }
        let unwrapped = self.unwrap(html).trimmingCharacters(in: .whitespacesAndNewlines)
        guard unwrapped.isEmpty == false else { return nil }
        return HtmlBodySanitizer.sanitize(unwrapped)
    }

    private static func unwrap(_ html: String) -> String {
        // The class value is bounded by `<`/`>` as well as the quote, so a
        // hostile unterminated attribute cannot make the scan run on.
        let pattern = "^\\s*<div class=\"formatted-content[^\"<>]*\">([\\s\\S]*)</div>\\s*$"
        guard
            let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
            let inner = Range(match.range(at: 1), in: html)
        else { return html }
        return String(html[inner])
    }
}
