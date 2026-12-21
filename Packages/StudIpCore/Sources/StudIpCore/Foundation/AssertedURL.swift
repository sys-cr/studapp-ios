//
// AssertedURL.swift
// StudIpCore / Foundation
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Compile-time-known URL helper as a replacement for
// `URL(string: "...")!` force-unwraps.
//
// Rationale: SwiftLint blocks force-unwrapping project-wide
// (`force_unwrapping_forbidden`). `URL.init(string:)` returns an
// Optional, however, because `String → URL` can legitimately fail
// for runtime strings. For **hardcoded constants** like the imprint
// link or institutional OAuth2 URLs in demo configs, the
// `Optional<URL>` overhead is wasted (the string parses on every
// build because it is a compile-time literal).
//
// Pattern: instead of `URL(string: "https://studapp2.de/impressum.html")!`
// callers use `.assert("https://studapp2.de/impressum.html")` (or
// `URL.assert(...)`). On a typo in the string, app boot crashes
// loudly and visibly (`preconditionFailure`) – the desired behavior
// for constants (programmer error, not a runtime edge case).
//

import Foundation

public extension URL {
    /// Builds a `URL` from a **compile-time-known string**.
    /// Crashes via `preconditionFailure(_:file:line:)` with a
    /// context-rich message if the string is not a valid URL – by
    /// design, for programmer-error constants.
    ///
    /// - Parameters:
    ///   - string: The hardcoded URL string. Must be a compile-time
    ///     literal; otherwise this call doesn't belong here.
    ///   - file: Call site of the caller, for the crash message.
    ///   - line: Line of the caller, for the crash message.
    ///
    /// > Important: **Never** call this with user input or a server
    /// > response. Use `URL(string:)` and handle the Optional
    /// > properly instead.
    static func assert(
        _ string: String,
        file: StaticString = #file,
        line: UInt = #line
    ) -> URL {
        guard let url = URL(string: string) else {
            preconditionFailure(
                "URL.assert: invalid hardcoded URL constant '\(string)' at \(file):\(line) – fix at compile time",
                file: file,
                line: line
            )
        }
        return url
    }
}
