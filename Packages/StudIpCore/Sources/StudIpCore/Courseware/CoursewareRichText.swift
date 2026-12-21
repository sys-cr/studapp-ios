//
//  CoursewareRichText.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The HTML of a `text` block, cut into pieces the app can show.
//
//  The web view that renders HTML only allows `img-src data:`, so pictures
//  cannot load inside it. The text is therefore split at top-level images:
//  the pieces before and after go to the web view, the picture in between
//  is shown natively. Layout tables (a picture next to text, see
//  `CoursewareLayoutTable`) are first rewritten into plain blocks, so
//  their pictures are cut out in reading order. An image inside any other
//  table or a list cannot be cut out without breaking it; it follows
//  after the block.
//
//  Internal images – `<img src>` on the instance's own host or relative
//  to it, path ending in `sendfile.php`, parameter `file_id` matching
//  `^[0-9a-f]{32}$` – are loaded through the file path
//  (`/file-refs/{id}`). Every other source is external and becomes a
//  link the person opens herself; it is never loaded. Links to files of
//  the instance are rewritten as described in `CoursewareFileLink`.
//
//  Input is bounded before parsing (`HtmlBodySanitizer.maxInputLength`)
//  and sanitized first; the splitter then works on the sanitizer's
//  canonical output, where a `>` inside an attribute value is always
//  escaped, so the first `>` after a `<` ends the tag.
//

import Foundation

/// A `text` block, ready to render.
public struct CoursewareRichText: Hashable, Sendable {
    /// Pieces in reading order.
    public let segments: [CoursewareTextSegment]
    /// The source was longer than the limit and has been cut.
    public let isTruncated: Bool

    /// Creates rich text from already split segments.
    public init(segments: [CoursewareTextSegment], isTruncated: Bool = false) {
        self.segments = segments
        self.isTruncated = isTruncated
    }
}

/// One piece of a `text` block.
public enum CoursewareTextSegment: Hashable, Sendable {
    /// Sanitized HTML for the web view.
    case html(String)
    /// A picture from Stud.IP's own file store.
    case image(CoursewareImage)
    /// A picture from elsewhere – only a link, never loaded. `url` is `nil`
    /// when the address is not safe to open.
    case externalImage(url: URL?, alt: String)
}

/// An internal picture of a `text` block.
public struct CoursewareImage: Hashable, Sendable {
    /// File-ref id (`^[0-9a-f]{32}$`).
    public let fileId: String
    /// `alt` text; VoiceOver falls back to the file name when it is empty.
    public let alt: String

    /// Creates an image reference.
    public init(fileId: String, alt: String) {
        self.fileId = fileId
        self.alt = alt
    }
}

public extension CoursewareRichText {
    /// Splits the HTML of a `text` block.
    ///
    /// - Parameters:
    ///   - html: Raw `payload.text`.
    ///   - instanceHost: Host of the Stud.IP instance; only images there
    ///     count as internal.
    static func parse(_ html: String, instanceHost: String?) -> CoursewareRichText {
        let limit = HtmlBodySanitizer.maxInputLength
        let isTruncated = html.count > limit
        let bounded = isTruncated ? String(html.prefix(limit)) : html
        let sanitized = HtmlBodySanitizer.sanitize(bounded)
        let unwrapped = CoursewareLayoutTable.unwrap(sanitized)
        var splitter = CoursewareHtmlSplitter(html: unwrapped, instanceHost: instanceHost?.lowercased())
        return CoursewareRichText(segments: splitter.split(), isTruncated: isTruncated)
    }
}

/// Classifies `<img src>` values.
enum CoursewareImageSource {
    /// The file id when `src` points at the instance's `sendfile.php`.
    ///
    /// Stud.IP's editor writes the address absolute, from the root
    /// (`/sendfile.php?…`) or relative to the instance's base URL
    /// (`sendfile.php?…`); a relative one without scheme and host resolves
    /// against the instance itself. A protocol-relative `//host/…` names
    /// its host and is checked like an absolute address.
    static func internalFileId(_ src: String, instanceHost: String?) -> String? {
        guard let components = URLComponents(string: src),
              self.isOnInstance(components, address: src, instanceHost: instanceHost)
        else { return nil }
        guard components.path == "sendfile.php" || components.path.hasSuffix("/sendfile.php") else { return nil }
        let ids = (components.queryItems ?? []).filter { $0.name == "file_id" }.compactMap(\.value)
        guard ids.count == 1, let id = ids.first, CoursewareIds.isValidFileId(id) else { return nil }
        return id
    }

    /// Whether the address is the instance's own: http(s) on its host, or
    /// relative without scheme and host.
    static func isOnInstance(_ components: URLComponents, address: String, instanceHost: String?) -> Bool {
        if let host = components.host?.lowercased() {
            guard let instanceHost, host == instanceHost else { return false }
            return ["http", "https"].contains(components.scheme?.lowercased() ?? "")
        }
        return components.scheme == nil && address.hasPrefix("//") == false
    }

    /// The `alt` text worth showing and reading out: empty when it only
    /// repeats an address or a file path – editors often put the file's
    /// download address there. VoiceOver then falls back to the file name.
    static func caption(alt: String, src: String) -> String {
        let text = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty == false else { return "" }
        if text == src || src.hasSuffix(text) { return "" }
        // A description has words; an address or a path is one run of
        // characters with separators, a query or a file extension.
        guard text.contains(where: \.isWhitespace) == false else { return text }
        let looksLikeAddress = text.contains("/") || text.contains("\\") || text.contains("?")
            || text.contains("=") || text.range(of: #"\.[A-Za-z0-9]{2,5}$"#, options: .regularExpression) != nil
        return looksLikeAddress ? "" : text
    }
}

/// Splits canonical sanitizer output at top-level `<img>` tags.
struct CoursewareHtmlSplitter {
    private struct OpenElement {
        let name: String
        let tag: String
    }

    /// Elements whose images follow after the block instead of being cut out.
    private static let containers: Set<String> = ["table", "ul", "ol", "dl"]
    /// Elements without an end tag.
    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"
    ]

    private let html: String
    private let instanceHost: String?
    private var stack: [OpenElement] = []
    private var current = ""
    private var segments: [CoursewareTextSegment] = []
    private var deferred: [CoursewareTextSegment] = []

    init(html: String, instanceHost: String?) {
        self.html = html
        self.instanceHost = instanceHost
    }

    mutating func split() -> [CoursewareTextSegment] {
        var rest = Substring(self.html)
        while let open = rest.firstIndex(of: "<") {
            self.current += rest[..<open]
            guard let close = rest[open...].firstIndex(of: ">") else {
                // Canonical output never leaves a tag open; drop a stray one.
                rest = rest[rest.endIndex...]
                break
            }
            self.handle(tag: String(rest[open ... close]))
            rest = rest[rest.index(after: close)...]
        }
        self.current += rest
        self.flush()
        return self.segments + self.deferred
    }

    private mutating func handle(tag: String) {
        let parsed = Self.parse(tag)
        if parsed.isEnd {
            self.current += tag
            if let index = self.stack.lastIndex(where: { $0.name == parsed.name }) {
                self.stack.removeSubrange(index...)
            }
            return
        }
        if parsed.name == "img" {
            self.handleImage(tag)
            return
        }
        if parsed.name == "a", let href = Self.attributes(of: tag)["href"],
           let link = CoursewareFileLink.rewrite(href: href, instanceHost: self.instanceHost) {
            // A file of the instance: opened in the app, with its icon.
            self.current += link.open + link.icon
            self.stack.append(OpenElement(name: "a", tag: link.open))
            return
        }
        self.current += tag
        if Self.voidElements.contains(parsed.name) == false, tag.hasSuffix("/>") == false {
            self.stack.append(OpenElement(name: parsed.name, tag: tag))
        }
    }

    private mutating func handleImage(_ tag: String) {
        let attributes = Self.attributes(of: tag)
        guard let segment = self.segment(src: attributes["src"] ?? "", alt: attributes["alt"] ?? "") else { return }
        if self.stack.contains(where: { Self.containers.contains($0.name) }) {
            self.deferred.append(segment)
            return
        }
        // Close what is open, emit the picture, reopen the same elements.
        for element in self.stack.reversed() {
            self.current += "</\(element.name)>"
        }
        self.flush()
        self.segments.append(segment)
        self.current = self.stack.map(\.tag).joined()
    }

    private func segment(src: String, alt: String) -> CoursewareTextSegment? {
        let source = src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard source.isEmpty == false else { return nil }
        let alt = CoursewareImageSource.caption(alt: alt, src: source)
        if let fileId = CoursewareImageSource.internalFileId(source, instanceHost: self.instanceHost) {
            return .image(CoursewareImage(fileId: fileId, alt: alt))
        }
        let url = URL(string: source).flatMap { ExternalLinkSanitizer.isSafe($0) ? $0 : nil }
        return .externalImage(url: url, alt: alt)
    }

    /// Ends the running HTML piece; a piece without visible text is dropped.
    private mutating func flush() {
        defer { self.current = "" }
        guard Self.hasVisibleContent(self.current) else { return }
        self.segments.append(.html(self.current))
    }

    static func hasVisibleContent(_ html: String) -> Bool {
        if html.contains("<hr") || html.contains("<table") { return true }
        var inTag = false
        for scalar in html.unicodeScalars {
            switch scalar {
            case "<": inTag = true
            case ">": inTag = false
            default:
                if inTag == false, CharacterSet.whitespacesAndNewlines.contains(scalar) == false { return true }
            }
        }
        return false
    }

    // MARK: - Tag parsing (canonical output only)

    private static func parse(_ tag: String) -> (name: String, isEnd: Bool) {
        var body = tag.dropFirst()
        let isEnd = body.first == "/"
        if isEnd { body = body.dropFirst() }
        let name = body.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == ":" || $0 == "." }
        return (name.lowercased(), isEnd)
    }

    /// Attribute values of a canonical tag (`name="value"`), entities decoded.
    static func attributes(of tag: String) -> [String: String] {
        var result: [String: String] = [:]
        var rest = Substring(tag)
        while let equals = rest.range(of: "=\"") {
            let nameRegion = rest[..<equals.lowerBound]
            let name = nameRegion.split(whereSeparator: { $0 == " " || $0 == "<" }).last.map(String.init) ?? ""
            let valueStart = equals.upperBound
            guard let quote = rest[valueStart...].firstIndex(of: "\"") else { break }
            let lowered = name.lowercased()
            if result[lowered] == nil {
                result[lowered] = Self.decodeEntities(String(rest[valueStart ..< quote]))
            }
            rest = rest[rest.index(after: quote)...]
        }
        return result
    }

    static func decodeEntities(_ value: String) -> String {
        guard value.contains("&") else { return value }
        return value
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
