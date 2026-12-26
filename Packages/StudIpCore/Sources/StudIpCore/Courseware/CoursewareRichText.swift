//
//  CoursewareRichText.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The HTML of a `text` block, ready for the web view.
//
//  Authors lay out Courseware text with tables, figures and pictures next
//  to text, so pictures stay where they are in the markup. The web view
//  only allows `img-src data:`; an internal picture therefore keeps its
//  tag with `src` set to a placeholder (`studapp-file:<id>`), which the
//  app replaces with the picture's data once it has loaded it natively.
//
//  Internal images – `<img src>` on the instance's own host or relative
//  to it, path ending in `sendfile.php`, parameter `file_id` matching
//  `^[0-9a-f]{32}$` – are loaded through the file path
//  (`/file-refs/{id}`). Every other source is external and becomes a
//  link the person opens herself; it is never loaded. Links to files of
//  the instance are rewritten as described in `CoursewareFileLink`.
//
//  Input is bounded before parsing (`HtmlBodySanitizer.maxInputLength`)
//  and sanitized first; the rewriter then works on the sanitizer's
//  canonical output, where a `>` inside an attribute value is always
//  escaped, so the first `>` after a `<` ends the tag.
//

import Foundation

/// A `text` block, ready to render.
public struct CoursewareRichText: Hashable, Sendable {
    /// Sanitized HTML; internal pictures carry ``CoursewareImage/placeholderSource``.
    public let html: String
    /// Internal pictures in reading order, each file once.
    public let images: [CoursewareImage]
    /// The source was longer than the limit and has been cut.
    public let isTruncated: Bool

    /// Creates rich text from already rewritten HTML.
    public init(html: String, images: [CoursewareImage] = [], isTruncated: Bool = false) {
        self.html = html
        self.images = images
        self.isTruncated = isTruncated
    }

    /// Whether the HTML shows anything besides whitespace.
    public var hasVisibleContent: Bool {
        CoursewareHtmlImages.hasVisibleContent(self.html)
    }
}

/// An internal picture of a `text` block.
public struct CoursewareImage: Hashable, Sendable {
    /// Scheme of the placeholder `src` an internal picture carries until it has loaded.
    public static let placeholderScheme = "studapp-file"

    /// File-ref id (`^[0-9a-f]{32}$`).
    public let fileId: String
    /// `alt` text; VoiceOver falls back to the file name when it is empty.
    public let alt: String

    /// Creates an image reference.
    public init(fileId: String, alt: String) {
        self.fileId = fileId
        self.alt = alt
    }

    /// The `src` attribute the picture carries in ``CoursewareRichText/html``.
    public var placeholderSource: String {
        "\(Self.placeholderScheme):\(self.fileId)"
    }

    /// `text` as it may stand between the quotes of an attribute.
    public static func attributeValue(_ text: String) -> String {
        CoursewareHtmlImages.escape(text)
    }
}

/// Class names the rewriter gives the markup it writes, for the stylesheet.
public enum CoursewareHtmlClass {
    /// Link in place of an external picture.
    public static let externalImage = "studapp-external-image"
}

public extension CoursewareRichText {
    /// Rewrites the HTML of a `text` block.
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
        var rewriter = CoursewareHtmlImages(html: sanitized, instanceHost: instanceHost?.lowercased())
        let rewritten = rewriter.rewrite()
        return CoursewareRichText(html: rewritten, images: rewriter.images, isTruncated: isTruncated)
    }

    /// Joins consecutive text blocks into one piece of HTML.
    static func joined(_ parts: [CoursewareRichText]) -> CoursewareRichText {
        var seen = Set<String>()
        let images = parts.flatMap(\.images).filter { seen.insert($0.fileId).inserted }
        return CoursewareRichText(
            html: parts.map(\.html).joined(separator: "\n"),
            images: images,
            isTruncated: parts.contains(where: \.isTruncated)
        )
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

/// Rewrites the `<img>` tags and the file links of canonical sanitizer output.
struct CoursewareHtmlImages {
    private let html: String
    private let instanceHost: String?
    private(set) var images: [CoursewareImage] = []
    private var seen = Set<String>()

    init(html: String, instanceHost: String?) {
        self.html = html
        self.instanceHost = instanceHost
    }

    mutating func rewrite() -> String {
        var output = ""
        var rest = Substring(self.html)
        while let open = rest.firstIndex(of: "<") {
            output += rest[..<open]
            guard let close = rest[open...].firstIndex(of: ">") else {
                // Canonical output never leaves a tag open; drop a stray one.
                rest = rest[rest.endIndex...]
                break
            }
            let tag = String(rest[open ... close])
            if Self.isImage(tag) {
                output += self.image(tag)
            } else if Self.isAnchor(tag), let href = Self.attributes(of: tag)["href"],
                      let link = CoursewareFileLink.rewrite(href: href, instanceHost: self.instanceHost) {
                // A file of the instance: opened in the app, with its icon.
                output += link.open + link.icon
            } else {
                output += tag
            }
            rest = rest[rest.index(after: close)...]
        }
        output += rest
        return output
    }

    /// An internal picture keeps its tag with the placeholder source; an
    /// external one becomes a link, or its `alt` text when the address is
    /// not safe to open.
    private mutating func image(_ tag: String) -> String {
        let attributes = Self.attributes(of: tag)
        let source = (attributes["src"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard source.isEmpty == false else { return "" }
        let alt = CoursewareImageSource.caption(alt: attributes["alt"] ?? "", src: source)
        if let fileId = CoursewareImageSource.internalFileId(source, instanceHost: self.instanceHost) {
            let image = CoursewareImage(fileId: fileId, alt: alt)
            if self.seen.insert(fileId).inserted { self.images.append(image) }
            // An `alt` that only repeats the address is not read out either.
            let captioned = Self.replacing("alt", in: tag, with: alt)
            // The placeholder is the only source; a candidate list could win
            // over it.
            let single = Self.removing("srcset", from: Self.removing("sizes", from: captioned))
            return Self.replacing("src", in: single, with: image.placeholderSource)
        }
        let url = URL(string: source).flatMap { ExternalLinkSanitizer.isSafe($0) ? $0 : nil }
        let label = Self.escape(alt.isEmpty ? (url?.host ?? "") : alt)
        guard let url else {
            return "<span class=\"\(CoursewareHtmlClass.externalImage)\">\(label)</span>"
        }
        return "<a class=\"\(CoursewareHtmlClass.externalImage)\" href=\"\(Self.escape(url.absoluteString))\">"
            + "\(label)</a>"
    }

    static func hasVisibleContent(_ html: String) -> Bool {
        if html.contains("<hr") || html.contains("<table") || html.contains("<img") { return true }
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

    private static func isImage(_ tag: String) -> Bool {
        let body = tag.dropFirst()
        guard body.lowercased().hasPrefix("img") else { return false }
        let next = body.dropFirst(3).first
        return next == nil || next == " " || next == ">" || next == "/"
    }

    private static func isAnchor(_ tag: String) -> Bool {
        let body = tag.dropFirst()
        guard body.first == "a" || body.first == "A" else { return false }
        let next = body.dropFirst().first
        return next == " " || next == ">"
    }

    /// The tag with the value of one of its attributes replaced.
    private static func replacing(_ attribute: String, in tag: String, with value: String) -> String {
        guard let start = tag.range(of: " \(attribute)=\"", options: .caseInsensitive),
              let end = tag[start.upperBound...].firstIndex(of: "\"")
        else { return tag }
        return String(tag[..<start.upperBound]) + Self.escape(value) + String(tag[end...])
    }

    /// The tag without one of its attributes.
    private static func removing(_ attribute: String, from tag: String) -> String {
        guard let start = tag.range(of: " \(attribute)=\"", options: .caseInsensitive),
              let end = tag[start.upperBound...].firstIndex(of: "\"")
        else { return tag }
        return String(tag[..<start.lowerBound]) + String(tag[tag.index(after: end)...])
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

    static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
