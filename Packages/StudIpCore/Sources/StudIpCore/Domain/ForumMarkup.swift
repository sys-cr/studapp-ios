//
//  ForumMarkup.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Builds the HTML a new posting is sent as.
//
//  Stud.IP stores a posting's `content` as HTML markup (the server runs it
//  through its own purifier). A reply the user typed is therefore wrapped as
//  HTML here before it is posted, and a quote is prepended as a blockquote
//  that mirrors what the Stud.IP web editor produces. Everything the user
//  typed is HTML-escaped first, so their text can never inject markup.
//

import Foundation

/// Turns typed plain text (and an optional quote) into the posting HTML the
/// Stud.IP forum expects. Pure and platform-neutral; shared by both apps.
public enum ForumMarkup {
    /// Escapes the five characters that are unsafe in HTML text / attributes.
    public static func escape(_ text: String) -> String {
        var out = text
        out = out.replacingOccurrences(of: "&", with: "&amp;")
        out = out.replacingOccurrences(of: "<", with: "&lt;")
        out = out.replacingOccurrences(of: ">", with: "&gt;")
        out = out.replacingOccurrences(of: "\"", with: "&quot;")
        out = out.replacingOccurrences(of: "'", with: "&#39;")
        return out
    }

    /// Escaped text with newlines turned into `<br>` (single) and blank lines
    /// into paragraph breaks – the minimum structure CKEditor markup needs.
    public static func paragraphs(fromPlainText text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let blocks = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return blocks
            .map { "<p>\(Self.escape($0).replacingOccurrences(of: "\n", with: "<br>"))</p>" }
            .joined()
    }

    /// The plain text a posting contributes itself, without the quotes it
    /// carries, so quoting an answer does not repeat what it was quoting.
    /// A posting that is nothing but a quote yields its whole text.
    public static func ownText(fromHtml html: String) -> String {
        let own = HtmlBodySanitizer.plainText(self.withoutQuotes(html))
        return own.isEmpty ? HtmlBodySanitizer.plainText(html) : own
    }

    /// `html` without its `<blockquote>` elements, nested ones included. An
    /// element that is never closed drops everything after it.
    private static func withoutQuotes(_ html: String) -> String {
        guard let tag = try? NSRegularExpression(pattern: "<(/?)blockquote\\b[^<>]*>", options: .caseInsensitive)
        else { return html }
        let text = html as NSString
        var output = ""
        var depth = 0
        var position = 0
        for match in tag.matches(in: html, range: NSRange(location: 0, length: text.length)) {
            if depth == 0 {
                output += text.substring(with: NSRange(location: position, length: match.range.location - position))
            }
            position = match.range.location + match.range.length
            depth = match.range(at: 1).length == 0 ? depth + 1 : max(0, depth - 1)
        }
        return depth == 0 ? output + text.substring(from: position) : output
    }

    /// A blockquote attributing `author`, carrying their posting's plain text.
    /// Prepended before the reply body when the user quotes a posting.
    public static func quote(author: String, plainText: String) -> String {
        let body = Self.escape(plainText.trimmingCharacters(in: .whitespacesAndNewlines))
            .replacingOccurrences(of: "\n", with: "<br>")
        let name = Self.escape(author)
        return "<blockquote><p><strong>\(name):</strong></p><p>\(body)</p></blockquote>"
    }

    /// The full HTML body for a reply: an optional quote followed by the
    /// user's typed text. Returns an empty string only when there is nothing
    /// to send (the caller should block posting on that).
    public static func replyBody(quoting quote: String?, plainText: String) -> String {
        let typed = Self.paragraphs(fromPlainText: plainText)
        if let quote, !quote.isEmpty {
            return quote + typed
        }
        return typed
    }
}
