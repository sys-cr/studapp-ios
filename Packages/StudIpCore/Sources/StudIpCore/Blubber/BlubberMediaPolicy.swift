//
// BlubberMediaPolicy.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Which pictures a chat may load. Only https URLs on the institution's
// own Stud.IP host are fetched: an image from anywhere else would tell a
// third party that – and when – someone read the message.
//

import Foundation

/// Rules for avatars and inline images in chat messages.
public enum BlubberMediaPolicy {
    /// Most images shown per message; further ones stay in the text as links.
    public static let maxImagesPerMessage = 4

    /// Whether `url` may be fetched for an institution served from `allowedHost`.
    public static func isLoadable(_ url: URL, allowedHost: String) -> Bool {
        guard
            url.scheme?.lowercased() == "https",
            url.user == nil, url.password == nil,
            let host = url.host?.lowercased(),
            allowedHost.isEmpty == false
        else { return false }
        return host == allowedHost.lowercased()
    }

    /// `src` of every `<img>` in a sanitised body, in order, at most
    /// ``maxImagesPerMessage``; entities in the attribute are decoded.
    /// Only `https` sources count: a tile opens its URL on tap, and any other
    /// scheme (an app deep link, `tel:`, plain `http`) must never be reachable
    /// from message content.
    public static func imageSources(inHtml html: String) -> [URL] {
        // `\\s` before `src`, not `\\b`: a word boundary also matches inside
        // `data-src`, and the greedy scan then preferred that attribute over
        // the real `src` (found by `BlubberMediaPolicyPropertyTests`). The
        // sanitized body always separates attributes with a space.
        // Bounded by `<` and `>` on every repetition: a scan never runs past
        // the tag it started in, so hostile input stays linear.
        let pattern = "<img\\b[^<>]*?\\ssrc\\s*=\\s*\"([^\"<>]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        var urls: [URL] = []
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range(at: 1), in: html) else { continue }
            let raw = String(html[range]).replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URL(string: raw), url.scheme?.lowercased() == "https" else { continue }
            guard urls.contains(url) == false else { continue }
            urls.append(url)
            if urls.count == self.maxImagesPerMessage { break }
        }
        return urls
    }

    /// Longest edge in pixels an image is decoded to for `points` at `scale`.
    public static func targetPixelSize(points: Double, scale: Double) -> Int {
        max(1, Int((points * scale).rounded(.up)))
    }
}
