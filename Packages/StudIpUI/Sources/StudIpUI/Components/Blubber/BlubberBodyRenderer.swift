//
// BlubberBodyRenderer.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Turns a sanitised Blubber body (a small HTML subset) into an
// AttributedString once, at write time – never a WKWebView per bubble.
// Whitelist: p, br, strong/b, em/i, u, s/del, code, pre, a[href https],
// ul/ol/li, blockquote, img (placeholder). Everything else is dropped
// with its tags, its text is kept.
//

import Foundation

/// Sanitised HTML subset → `AttributedString` for chat bubbles.
public enum BlubberBodyRenderer {
    /// Placeholder shown in place of an inline image.
    public static let imagePlaceholder = "[\u{1F5BC}]"

    /// Renders `html`; unknown tags contribute their text only. With
    /// `imagePlaceholders == false` images leave no mark in the text
    /// (the caller shows them as tiles).
    public static func render(_ html: String, imagePlaceholders: Bool = true) -> AttributedString {
        var builder = Builder(imagePlaceholders: imagePlaceholders)
        for token in self.tokenize(html) {
            switch token {
            case let .text(text): builder.appendText(text)
            case let .open(name, attributes): builder.open(name, attributes: attributes)
            case let .close(name): builder.close(name)
            }
        }
        return builder.finish()
    }

    // MARK: - Tokenizer

    enum Token: Equatable {
        case text(String)
        case open(String, [String: String])
        case close(String)
    }

    static func tokenize(_ html: String) -> [Token] {
        guard let regex = try? NSRegularExpression(pattern: "<(/?)([a-zA-Z0-9]+)([^>]*)>") else { return [.text(html)] }
        var tokens: [Token] = []
        var cursor = html.startIndex
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard
                let range = Range(match.range, in: html),
                let slash = Range(match.range(at: 1), in: html),
                let nameRange = Range(match.range(at: 2), in: html),
                let attributeRange = Range(match.range(at: 3), in: html)
            else { continue }
            if cursor < range.lowerBound { tokens.append(.text(String(html[cursor ..< range.lowerBound]))) }
            tokens.append(contentsOf: self.tagTokens(
                closing: html[slash].isEmpty == false,
                name: html[nameRange].lowercased(),
                rawAttributes: String(html[attributeRange])
            ))
            cursor = range.upperBound
        }
        if cursor < html.endIndex { tokens.append(.text(String(html[cursor...]))) }
        return tokens
    }

    private static func tagTokens(closing: Bool, name: String, rawAttributes: String) -> [Token] {
        if closing { return [.close(name)] }
        var tokens: [Token] = [.open(name, self.attributes(from: rawAttributes))]
        if rawAttributes.hasSuffix("/"), name != "br", name != "img" { tokens.append(.close(name)) }
        return tokens
    }

    private static func attributes(from raw: String) -> [String: String] {
        guard let regex = try? NSRegularExpression(pattern: "([a-zA-Z-]+)\\s*=\\s*\"([^\"]*)\"") else { return [:] }
        var result: [String: String] = [:]
        for match in regex.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
            guard
                let key = Range(match.range(at: 1), in: raw),
                let value = Range(match.range(at: 2), in: raw)
            else { continue }
            result[raw[key].lowercased()] = self.decodeEntities(String(raw[value]))
        }
        return result
    }

    static func decodeEntities(_ text: String) -> String {
        var output = text
        let pattern = "&#(x[0-9a-fA-F]{1,6}|[0-9]{1,7});"
        guard let numeric = try? NSRegularExpression(pattern: pattern) else { return output }
        for match in numeric.matches(in: output, range: NSRange(output.startIndex..., in: output)).reversed() {
            guard
                let whole = Range(match.range, in: output),
                let digits = Range(match.range(at: 1), in: output)
            else { continue }
            let token = output[digits]
            let value = token.hasPrefix("x") ? UInt32(token.dropFirst(), radix: 16) : UInt32(token)
            guard let value, let scalar = Unicode.Scalar(value) else { continue }
            output.replaceSubrange(whole, with: String(Character(scalar)))
        }
        let named = [
            ("&nbsp;", "\u{00A0}"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&amp;", "&")
        ]
        for (entity, character) in named {
            output = output.replacingOccurrences(of: entity, with: character)
        }
        return output
    }
}

// MARK: - Builder

/// What a whitelisted tag does to the builder.
private enum TagAction {
    case style(String)
    case block(BlockKind)
    case link
    case image

    enum BlockKind { case paragraph, lineBreak, quote, list(ordered: Bool), item, preformatted }

    static let byTag: [String: TagAction] = [
        "strong": .style("bold"), "b": .style("bold"),
        "em": .style("italic"), "i": .style("italic"),
        "u": .style("underline"),
        "s": .style("strike"), "del": .style("strike"), "strike": .style("strike"),
        "code": .style("code"),
        "pre": .block(.preformatted), "br": .block(.lineBreak),
        "p": .block(.paragraph), "div": .block(.paragraph), "blockquote": .block(.quote),
        "ul": .block(.list(ordered: false)), "ol": .block(.list(ordered: true)), "li": .block(.item),
        "a": .link, "img": .image
    ]
}

private struct Builder {
    let imagePlaceholders: Bool
    private var output = AttributedString()
    private var styles: [String: Int] = [:]
    /// Open anchors; `nil` for an unsafe target, whose text stays plain.
    private var links: [URL?] = []
    private var lists: [(ordered: Bool, index: Int)] = []

    private func active(_ style: String) -> Bool {
        (self.styles[style] ?? 0) > 0
    }

    mutating func appendText(_ raw: String) {
        let decoded = BlubberBodyRenderer.decodeEntities(raw)
        let text = self.active("pre") ? decoded : self.collapsed(decoded)
        guard text.isEmpty == false else { return }
        var run = AttributedString(text)
        run.inlinePresentationIntent = self.inlineIntent
        if self.active("underline") { run.underlineStyle = .single }
        if case let link?? = self.links.last { run.link = link }
        self.output.append(run)
    }

    private var inlineIntent: InlinePresentationIntent? {
        var intent: InlinePresentationIntent = []
        if self.active("bold") { intent.insert(.stronglyEmphasized) }
        if self.active("italic") { intent.insert(.emphasized) }
        if self.active("strike") { intent.insert(.strikethrough) }
        if self.active("code") || self.active("pre") { intent.insert(.code) }
        return intent.isEmpty ? nil : intent
    }

    mutating func open(_ name: String, attributes: [String: String]) {
        switch TagAction.byTag[name] {
        case let .style(style): self.styles[style, default: 0] += 1
        case let .block(kind): self.openBlock(kind)
        case .link: self.links.append(Self.safeLink(attributes["href"]))
        case .image:
            if self.imagePlaceholders { self.output.append(AttributedString(BlubberBodyRenderer.imagePlaceholder)) }
        case nil: break
        }
    }

    mutating func close(_ name: String) {
        switch TagAction.byTag[name] {
        case let .style(style): self.styles[style] = max(0, (self.styles[style] ?? 0) - 1)
        case let .block(kind): self.closeBlock(kind)
        case .link: _ = self.links.popLast()
        case .image, nil: break
        }
    }

    private mutating func openBlock(_ kind: TagAction.BlockKind) {
        switch kind {
        case .lineBreak: self.output.append(AttributedString("\n"))
        case .paragraph: self.breakLine()
        case .preformatted: self.styles["pre", default: 0] += 1; self.breakLine()
        case .quote: self.breakLine(); self.output.append(AttributedString("\u{201C}"))
        case let .list(ordered): self.lists.append((ordered, 0)); self.breakLine()
        case .item: self.openListItem()
        }
    }

    private mutating func closeBlock(_ kind: TagAction.BlockKind) {
        switch kind {
        case .lineBreak: break
        case .paragraph, .item: self.breakLine()
        case .preformatted: self.styles["pre"] = max(0, (self.styles["pre"] ?? 0) - 1); self.breakLine()
        case .quote: self.output.append(AttributedString("\u{201D}")); self.breakLine()
        case .list: _ = self.lists.popLast(); self.breakLine()
        }
    }

    func finish() -> AttributedString {
        var result = self.output
        while result.characters.last == "\n" {
            result.removeSubrange(result.index(beforeCharacter: result.endIndex)...)
        }
        while result.characters.first == "\n" {
            result.removeSubrange(..<result.index(afterCharacter: result.startIndex))
        }
        return result
    }

    // MARK: - Helpers

    private var endsWithNewline: Bool {
        self.output.characters.isEmpty || self.output.characters.last == "\n"
    }

    private mutating func breakLine() {
        guard self.endsWithNewline == false else { return }
        if self.output.characters.last == " " {
            self.output.removeSubrange(self.output.index(beforeCharacter: self.output.endIndex)...)
        }
        self.output.append(AttributedString("\n"))
    }

    private mutating func openListItem() {
        self.breakLine()
        guard var list = self.lists.popLast() else { return }
        list.index += 1
        self.lists.append(list)
        let indent = String(repeating: "    ", count: max(0, self.lists.count - 1))
        self.output.append(AttributedString(indent + (list.ordered ? "\(list.index). " : "\u{2022} ")))
    }

    private static func safeLink(_ href: String?) -> URL? {
        guard let href, let url = URL(string: href), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    /// HTML whitespace: runs collapse to one space, and a space directly
    /// after a line break or another space is dropped.
    private func collapsed(_ text: String) -> String {
        var result = ""
        var pendingSpace = false
        for character in text {
            if character.isWhitespace { pendingSpace = true; continue }
            if pendingSpace, result.isEmpty == false || self.endsWithSpaceOrBreak == false { result += " " }
            pendingSpace = false
            result.append(character)
        }
        if pendingSpace, result.isEmpty == false || self.endsWithSpaceOrBreak == false { result += " " }
        return result
    }

    private var endsWithSpaceOrBreak: Bool {
        guard let last = self.output.characters.last else { return true }
        return last == "\n" || last == " "
    }
}
