//
//  HtmlTokenRewriter.swift
//  StudIpCore / Sanitization
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The single pass behind ``HtmlBodySanitizer/sanitize(_:)``. It follows
//  the tag-open, tag-name and attribute states of the WHATWG tokenizer
//  closely enough that it splits a tag where a browser splits it, and it
//  writes each surviving tag back in one canonical form. Every index moves
//  forward only, so the work is linear in the input length.
//

import Foundation

/// Rewrites untrusted HTML into canonical, script-free markup.
struct HtmlTokenRewriter {
    /// Elements a browser reads as raw text up to their end tag. They are
    /// dropped together with that content: `<style>` carries CSS, `<iframe>`
    /// and `<noscript>` would render a second document.
    static let droppedWithContent: Set<String> = ["script", "style", "iframe", "noscript", "noembed", "noframes"]

    /// Elements that are dropped as tags; their content (if any) is ordinary
    /// markup and goes through the same rules as everything else.
    static let droppedTags: Set<String> = [
        "object", "embed", "form", "meta", "link", "base", "applet", "frame", "frameset"
    ]

    /// Written instead of an attribute value that carries a script URL.
    static let blockedValue = "blocked:"

    private let chars: [Unicode.Scalar]
    private var index = 0
    /// A `String`, not a `UnicodeScalarView`: appending a literal to the
    /// scalar view copies the whole buffer and made the pass quadratic.
    private var output = ""

    init(_ html: String) {
        self.chars = Array(html.unicodeScalars)
    }

    mutating func rewrite() -> String {
        while self.index < self.chars.count {
            let scalar = self.chars[self.index]
            if scalar == "<" {
                self.consumeMarkup()
            } else {
                // A NUL in text is replaced by the browser anyway; dropping it
                // keeps it out of every later string comparison.
                if scalar != "\u{0}" { self.output.unicodeScalars.append(scalar) }
                self.index += 1
            }
        }
        return self.output
    }

    // MARK: - Tag open

    private mutating func consumeMarkup() {
        let next = self.scalar(at: self.index + 1)
        if let next, Self.isASCIILetter(next) {
            self.consumeTag(nameStart: self.index + 1, isEndTag: false)
        } else if next == "/" {
            if let first = self.scalar(at: self.index + 2), Self.isASCIILetter(first) {
                self.consumeTag(nameStart: self.index + 2, isEndTag: true)
            } else {
                self.skipBogusComment(from: self.index + 2)
            }
        } else if next == "!" {
            if self.matches("<!--", at: self.index) {
                self.skipComment()
            } else {
                self.skipBogusComment(from: self.index + 2)
            }
        } else if next == "?" {
            self.skipBogusComment(from: self.index + 1)
        } else {
            // A `<` that opens no tag is text; escaped, so no later reader
            // (a regex in the app, a second sanitizer pass) sees a tag start.
            self.output += "&lt;"
            self.index += 1
        }
    }

    private mutating func skipComment() {
        var j = self.index + 4
        while j < self.chars.count {
            if self.matches("-->", at: j) {
                self.index = j + 3
                return
            }
            j += 1
        }
        self.index = self.chars.count
    }

    private mutating func skipBogusComment(from start: Int) {
        var j = start
        while j < self.chars.count, self.chars[j] != ">" {
            j += 1
        }
        self.index = min(j + 1, self.chars.count)
    }

    // MARK: - Tags

    private struct Attribute {
        let name: String
        let value: String?
    }

    private mutating func consumeTag(nameStart: Int, isEndTag: Bool) {
        var cursor = nameStart
        while cursor < self.chars.count, Self.endsName(self.chars[cursor]) == false {
            cursor += 1
        }
        let rawName = self.string(nameStart ..< cursor)
        let name = rawName.lowercased()
        let tail = self.readAttributes(from: cursor)
        // A tag still open at the end would be closed by the `>` of the
        // page the body is embedded in; nothing of it is kept.
        guard let end = tail.end else {
            self.index = self.chars.count
            return
        }
        self.index = end
        if isEndTag == false, Self.droppedWithContent.contains(name) {
            self.index = self.endTagStart(of: name, from: self.index) ?? self.chars.count
            return
        }
        guard Self.droppedWithContent.contains(name) == false,
              Self.droppedTags.contains(name) == false,
              Self.isValidName(rawName)
        else { return }
        self.write(
            rawName: rawName,
            attributes: isEndTag ? [] : tail.attributes,
            isEndTag: isEndTag,
            selfClosing: tail.selfClosing
        )
    }

    /// Attributes of one tag up to its `>`; `end` is the index after the
    /// `>`, or `nil` when the input ends first.
    private func readAttributes(from start: Int) -> (attributes: [Attribute], selfClosing: Bool, end: Int?) {
        var cursor = start
        var attributes: [Attribute] = []
        var selfClosing = false
        while cursor < self.chars.count {
            let scalar = self.chars[cursor]
            if Self.isSpace(scalar) {
                cursor += 1
            } else if scalar == "/" {
                cursor += 1
                selfClosing = self.scalar(at: cursor) == ">"
            } else if scalar == ">" {
                return (attributes, selfClosing, cursor + 1)
            } else {
                selfClosing = false
                attributes.append(self.readAttribute(from: &cursor))
            }
        }
        return (attributes, selfClosing, nil)
    }

    /// Reads one attribute starting at `cursor` (a non-space, non-`/`,
    /// non-`>`) and leaves `cursor` after it.
    private func readAttribute(from cursor: inout Int) -> Attribute {
        let nameStart = cursor
        // The first character belongs to the name even if it is `=` or a quote.
        cursor += 1
        while cursor < self.chars.count, Self.endsName(self.chars[cursor]) == false, self.chars[cursor] != "=" {
            cursor += 1
        }
        let name = self.string(nameStart ..< cursor)
        var position = self.skipSpaces(from: cursor)
        guard position < self.chars.count, self.chars[position] == "=" else {
            cursor = position
            return Attribute(name: name, value: nil)
        }
        position = self.skipSpaces(from: position + 1)
        let valueStart: Int
        let value: String
        if let quote = self.scalar(at: position), quote == "\"" || quote == "'" {
            valueStart = position + 1
            position = valueStart
            while position < self.chars.count, self.chars[position] != quote {
                position += 1
            }
            value = self.string(valueStart ..< position)
            position = min(position + 1, self.chars.count)
        } else {
            valueStart = position
            while position < self.chars.count, Self.isSpace(self.chars[position]) == false,
                  self.chars[position] != ">" {
                position += 1
            }
            value = self.string(valueStart ..< position)
        }
        cursor = position
        return Attribute(name: name, value: value)
    }

    private mutating func write(rawName: String, attributes: [Attribute], isEndTag: Bool, selfClosing: Bool) {
        var tag = isEndTag ? "</" : "<"
        tag += rawName
        for attribute in attributes {
            let lowered = attribute.name.lowercased()
            guard Self.isValidName(attribute.name), lowered.hasPrefix("on") == false else { continue }
            tag += " " + attribute.name
            if let value = attribute.value {
                let safe = Self.isScriptURL(value) ? Self.blockedValue : value
                tag += "=\"" + Self.escapeAttribute(safe) + "\""
            }
        }
        if selfClosing, isEndTag == false { tag += "/" }
        tag += ">"
        self.output += tag
    }

    /// Index of the `</name` that ends a raw-text element, or `nil`.
    private func endTagStart(of name: String, from start: Int) -> Int? {
        let needle = Array("</\(name)".unicodeScalars)
        var j = start
        while j + needle.count <= self.chars.count {
            if self.matchesCaseInsensitive(needle, at: j) {
                let after = self.scalar(at: j + needle.count)
                if after == nil || after.map({ Self.isSpace($0) || $0 == "/" || $0 == ">" }) == true {
                    return j
                }
            }
            j += 1
        }
        return nil
    }

    // MARK: - Attribute values

    /// Whether `value` names a script-running URL once decoded the way a
    /// URL parser sees it: character references resolved, every blank and
    /// control character gone, case folded. `contains`, not `hasPrefix`, so
    /// list-valued attributes (`srcset`, SVG `values`) are covered too.
    static func isScriptURL(_ value: String) -> Bool {
        let folded = String(String.UnicodeScalarView(self.decodeReferences(value).filter { $0.value > 0x20 }))
            .lowercased()
        return folded.contains("javascript:") || folded.contains("vbscript:") || folded.contains("data:text/html")
    }

    /// Resolves numeric references (`&#106;`, `&#x6A`, with or without `;`)
    /// and the named ones that can spell a scheme (`&colon;`, `&tab;`,
    /// `&newline;`, `&sol;`).
    private static func decodeReferences(_ value: String) -> [Unicode.Scalar] {
        let named: [String: Unicode.Scalar] = ["colon": ":", "tab": "\t", "newline": "\n", "sol": "/"]
        let chars = Array(value.unicodeScalars)
        var result: [Unicode.Scalar] = []
        var i = 0
        while i < chars.count {
            guard chars[i] == "&" else {
                result.append(chars[i])
                i += 1
                continue
            }
            if let (scalar, length) = self.numericReference(chars, at: i) {
                result.append(scalar)
                i += length
                continue
            }
            var j = i + 1
            while j < chars.count, j - i <= 8, self.isASCIILetter(chars[j]) {
                j += 1
            }
            let word = String(String.UnicodeScalarView(chars[(i + 1) ..< j])).lowercased()
            if j < chars.count, chars[j] == ";", let scalar = named[word] {
                result.append(scalar)
                i = j + 1
            } else {
                result.append("&")
                i += 1
            }
        }
        return result
    }

    private static func numericReference(_ chars: [Unicode.Scalar], at start: Int) -> (Unicode.Scalar, Int)? {
        var j = start + 1
        guard j < chars.count, chars[j] == "#" else { return nil }
        j += 1
        let hex = j < chars.count && (chars[j] == "x" || chars[j] == "X")
        if hex { j += 1 }
        let digitsStart = j
        var value: UInt32 = 0
        while j < chars.count, let digit = Int(String(chars[j]), radix: hex ? 16 : 10) {
            // Saturate instead of overflowing; anything this large is no scheme letter.
            value = value > 0x10FFFF ? value : value &* (hex ? 16 : 10) &+ UInt32(digit)
            j += 1
        }
        guard j > digitsStart else { return nil }
        if j < chars.count, chars[j] == ";" { j += 1 }
        return (Unicode.Scalar(value) ?? "\u{FFFD}", j - start)
    }

    private static func escapeAttribute(_ value: String) -> String {
        var escaped = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": escaped += "&quot;"
            case "<": escaped += "&lt;"
            case ">": escaped += "&gt;"
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return escaped
    }

    // MARK: - Character classes

    private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        (scalar >= "a" && scalar <= "z") || (scalar >= "A" && scalar <= "Z")
    }

    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{0C}"
    }

    private static func endsName(_ scalar: Unicode.Scalar) -> Bool {
        self.isSpace(scalar) || scalar == "/" || scalar == ">"
    }

    /// Names are written back only if they are plain ASCII identifiers; a
    /// name holding quotes or `<` is garbage a browser would keep verbatim.
    private static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, self.isASCIILetter(first) || first == "_" else { return false }
        return name.unicodeScalars.allSatisfy { scalar in
            self.isASCIILetter(scalar) || (scalar >= "0" && scalar <= "9") || "-_:.".unicodeScalars.contains(scalar)
        }
    }

    // MARK: - Helpers

    private func scalar(at position: Int) -> Unicode.Scalar? {
        position < self.chars.count ? self.chars[position] : nil
    }

    private func skipSpaces(from start: Int) -> Int {
        var j = start
        while j < self.chars.count, Self.isSpace(self.chars[j]) {
            j += 1
        }
        return j
    }

    private func string(_ range: Range<Int>) -> String {
        String(String.UnicodeScalarView(self.chars[range]))
    }

    private func matches(_ literal: String, at position: Int) -> Bool {
        let needle = Array(literal.unicodeScalars)
        guard position + needle.count <= self.chars.count else { return false }
        return needle.indices.allSatisfy { self.chars[position + $0] == needle[$0] }
    }

    private func matchesCaseInsensitive(_ needle: [Unicode.Scalar], at position: Int) -> Bool {
        needle.indices.allSatisfy { offset in
            let scalar = self.chars[position + offset]
            let folded = scalar >= "A" && scalar <= "Z" ? Unicode.Scalar(scalar.value + 32) ?? scalar : scalar
            return folded == needle[offset]
        }
    }
}
