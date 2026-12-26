//
// ServerOutputPreamble.swift
// StudIpCore / Files
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// PHP's own diagnostics in front of a downloaded file.
//
// Stud.IP's core route `file-refs/{id}/content` reads
// `$fileRef->file->metadata['access_type']` without checking that
// `metadata` is set. For an ordinary upload the column is `NULL`, so
// PHP 8 raises "Trying to access array offset on value of type null"
// (twice: the `proxy` and the `redirect` check). On an instance with
// `display_errors` on, PHP writes these warnings into the response in
// front of the file, while `Content-Type` and `Content-Length` still
// describe the file itself. `sendfile.php`, which the web uses, guards
// the same access with `isset` and is not affected.
//
// The body then is the warning text followed by the file, cut short by
// the length of the warnings whenever `Content-Length` was sent. A PDF
// reader skips leading junk, so documents often still open; an image
// decoder does not, so Courseware pictures stayed blank.
//
// The warnings come in PHP's two display formats:
//
//     <br />\n<b>Warning</b>:  Trying to … in <b>/…/FileRefsContentShow.php</b> on line <b>52</b><br />\n
//     \nWarning: Trying to … in /…/FileRefsContentShow.php on line 52\n
//

import Foundation

enum ServerOutputPreamble {
    /// How far into a body the warnings are looked for.
    static let scanLimit = 16 * 1_024

    /// One or more PHP diagnostics at the very start of the body, each
    /// ending with PHP's "on line N".
    private static let pattern: NSRegularExpression? = {
        let start = #"(?:<br />)?\r?\n?(?:<b>)?(?:Warning|Notice|Deprecated|Strict Standards)(?:</b>)?:"#
        let end = #"[^\n]*? on line (?:<b>)?[0-9]+(?:</b>)?(?:<br />)?\r?\n?"#
        return try? NSRegularExpression(pattern: #"\A(?:"# + start + end + ")+")
    }()

    /// Number of bytes PHP diagnostics take up at the start of `head`, or
    /// `nil` when `head` does not start with them.
    static func length(in head: Data) -> Int? {
        guard let pattern, head.isEmpty == false else { return nil }
        // Latin-1 maps every byte to one UTF-16 unit, so the match range is
        // a byte range.
        guard let text = String(data: head.prefix(self.scanLimit), encoding: .isoLatin1) else { return nil }
        let string = text as NSString
        guard let match = pattern.firstMatch(in: text, range: NSRange(location: 0, length: string.length)),
              match.range.location == 0, match.range.length > 0
        else { return nil }
        return match.range.length
    }

    /// Number of bytes PHP diagnostics of the server take up at the start of
    /// a file of type `mimeType`. A type that says nothing about the content
    /// may be a log file, which starts with such lines on its own: there
    /// they count only when they name the server's own JSON:API code.
    static func length(in head: Data, mimeType: String) -> Int? {
        guard self.appliesTo(mimeType: mimeType), let length = self.length(in: head) else { return nil }
        guard self.isUnspecific(mimeType) else { return length }
        return head.prefix(length).range(of: Data("/JsonApi/".utf8)) == nil ? nil : length
    }

    private static func isUnspecific(_ mimeType: String) -> Bool {
        let lowered = mimeType.lowercased()
        return lowered.isEmpty || lowered.hasPrefix("application/octet-stream") || lowered.hasPrefix("application/x-")
    }

    /// Whether a file of this MIME type can start with such text on its
    /// own; then its body is taken as it is.
    private static func appliesTo(mimeType: String) -> Bool {
        let lowered = mimeType.lowercased()
        return lowered.hasPrefix("text/") == false
            && lowered.contains("html") == false
            && lowered.contains("json") == false
            && lowered.contains("xml") == false
    }
}
