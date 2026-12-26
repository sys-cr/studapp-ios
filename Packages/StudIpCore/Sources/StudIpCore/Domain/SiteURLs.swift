//
//  SiteURLs.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Web addresses on the Stud.IP site the app is signed in to. A site may be
//  installed below a path (`https://host/studip/`), so web pages are
//  resolved against the installation root, never against the host alone.
//
//  Addresses a site hands back (a web-login ticket, a calendar
//  subscription) are held against that site: the same origin and a path
//  inside the installation root. A dot segment that would step out of the
//  installation – plain or percent-encoded – fails the check, and so does a
//  separator hidden by percent-encoding, which a server could read as one.
//

import Foundation

/// Builds and checks web addresses of one Stud.IP installation.
public enum SiteURLs {
    /// The path segment the JSON:API entry point lives in.
    static let jsonApiSegment = "jsonapi.php"

    /// The installation root of a JSON:API base URL: everything before
    /// `jsonapi.php`, ending in a slash, without query or fragment –
    /// `https://host/studip/jsonapi.php/v1/` → `https://host/studip/`. A URL
    /// without `jsonapi.php` yields the root of its host. `nil` when the URL
    /// has no host.
    public static func root(ofJsonApiBase jsonApiBase: URL) -> URL? {
        guard var components = URLComponents(url: jsonApiBase, resolvingAgainstBaseURL: true),
              let host = components.host, host.isEmpty == false
        else { return nil }
        let path = components.percentEncodedPath
        let rootPath = if let marker = path.range(of: "/" + self.jsonApiSegment) {
            String(path[..<marker.lowerBound]) + "/"
        } else {
            "/"
        }
        components.percentEncodedPath = rootPath
        components.percentEncodedQuery = nil
        components.percentEncodedFragment = nil
        return components.url
    }

    /// `root` as a directory: its path ends in a slash, without query or
    /// fragment, so relative paths resolve below it. `nil` when the URL has
    /// no host.
    public static func directory(_ root: URL) -> URL? {
        guard var components = URLComponents(url: root, resolvingAgainstBaseURL: true),
              let host = components.host, host.isEmpty == false
        else { return nil }
        let path = components.percentEncodedPath
        components.percentEncodedPath = path.hasSuffix("/") ? path : path + "/"
        components.percentEncodedQuery = nil
        components.percentEncodedFragment = nil
        return components.url
    }

    /// `relativePath` (e.g. `dispatch.php/course/details/index?cid=…`; a
    /// leading slash is ignored) resolved below the installation `root`.
    /// `nil` when the result would lie outside the installation or
    /// `relativePath` names a scheme or host of its own.
    public static func page(_ relativePath: String, below root: URL) -> URL? {
        let relative = relativePath.drop { $0 == "/" }
        guard let base = self.directory(root),
              let parsed = URLComponents(string: String(relative)),
              parsed.scheme == nil, parsed.host == nil,
              let url = URL(string: String(relative), relativeTo: base)?.absoluteURL,
              self.isPage(url, of: base)
        else { return nil }
        return url
    }

    /// The page `path` (relative to `dispatch.php/course/`) of one course.
    public static func coursePage(_ path: String, courseId: String, below root: URL) -> URL? {
        guard let id = courseId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return self.page("dispatch.php/course/\(path)?cid=\(id)", below: root)
    }

    /// Whether `url` is a web page of the installation at `root`: an
    /// allowed scheme (``OrganizationURLPolicy/isAllowedURL(_:)``), no user
    /// info, the origin of `root`, and a path inside the root's path.
    public static func isPage(_ url: URL, of root: URL) -> Bool {
        guard OrganizationURLPolicy.isAllowedURL(url),
              OrganizationURLPolicy.isSameOrigin(url, as: root)
        else { return false }
        return self.isInside(url, root: root)
    }

    /// Whether `url` is a `webcal` address of the installation at `root`:
    /// the root's host on the https default port, given or left out, and a
    /// path inside the root's path. Calendar apps fetch `webcal` over https
    /// on that port, so any other port or host would hand the address to a
    /// different server.
    public static func isWebcal(_ url: URL, of root: URL) -> Bool {
        guard url.scheme?.lowercased() == "webcal",
              url.user == nil, url.password == nil,
              let host = url.host?.lowercased(), host.isEmpty == false,
              host == root.host?.lowercased(),
              url.port == nil || url.port == 443
        else { return false }
        return self.isInside(url, root: root)
    }

    /// The `webcal` form of the page `relativePath` below `root`. `nil`
    /// unless `root` is https on the default port – the calendar app would
    /// fetch any other root from a different place.
    public static func webcal(_ relativePath: String, below root: URL) -> URL? {
        guard root.scheme?.lowercased() == "https",
              root.port == nil || root.port == 443,
              let page = self.page(relativePath, below: root),
              var components = URLComponents(url: page, resolvingAgainstBaseURL: true)
        else { return nil }
        components.scheme = "webcal"
        components.port = nil
        return components.url
    }

    /// Whether `target` stays on the installation `origin` belongs to: the
    /// same origin and a path inside everything before the first `*.php`
    /// segment of `origin`. An address without such a segment, or one of a
    /// site at the root of its host, allows the whole origin.
    public static func isSameSite(_ target: URL, as origin: URL) -> Bool {
        guard CrossOriginRedirectGuard.isSameOrigin(target, origin) else { return false }
        guard var root = URLComponents(url: origin, resolvingAgainstBaseURL: true),
              let rootPath = self.pathBeforeScript(root.percentEncodedPath), rootPath != "/"
        else { return true }
        root.percentEncodedPath = rootPath
        root.percentEncodedQuery = nil
        root.percentEncodedFragment = nil
        return root.url.map { self.isInside(target, root: $0) } ?? false
    }

    /// `path` up to and including the slash before its first `*.php`
    /// segment; `nil` when no segment names a script.
    static func pathBeforeScript(_ path: String) -> String? {
        var before = ""
        for segment in path.split(separator: "/", omittingEmptySubsequences: false) {
            if segment.lowercased().hasSuffix(".php") { return before }
            before += segment + "/"
        }
        return nil
    }

    // MARK: - Path rules

    /// Whether the path of `url` lies inside the path of `root` and carries
    /// no dot segment. Below a path it must not hide a separator either; a
    /// site at the root of its host has nothing to step out of.
    private static func isInside(_ url: URL, root: URL) -> Bool {
        guard let target = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let base = URLComponents(url: root, resolvingAgainstBaseURL: true)
        else { return false }
        let path = target.percentEncodedPath.isEmpty ? "/" : target.percentEncodedPath
        let rootPath = base.percentEncodedPath.hasSuffix("/") ? base.percentEncodedPath : base.percentEncodedPath + "/"
        guard self.hasDotSegment(path) == false else { return false }
        guard rootPath == "/" || self.hidesSeparator(path) == false else { return false }
        return path.hasPrefix(rootPath) || path + "/" == rootPath
    }

    /// Whether a segment of `path` is `.` or `..`, also percent-encoded.
    private static func hasDotSegment(_ path: String) -> Bool {
        path.split(separator: "/", omittingEmptySubsequences: false).contains { segment in
            let decoded = segment.removingPercentEncoding ?? String(segment)
            return decoded == "." || decoded == ".."
        }
    }

    /// Whether `path` carries a separator other than its plain slashes: a
    /// `;`, or a slash, backslash or `;` behind percent-encoding of any
    /// depth. Servers and proxies disagree on whether `..%2Fother` or
    /// `..;/other` steps out of a directory.
    private static func hidesSeparator(_ path: String) -> Bool {
        path.split(separator: "/", omittingEmptySubsequences: false).contains { segment in
            var text = String(segment)
            for _ in 0 ..< self.maxDecodingRounds {
                if text == "." || text == ".." { return true }
                let lowered = text.lowercased()
                if self.hiddenSeparators.contains(where: lowered.contains) { return true }
                guard let decoded = text.removingPercentEncoding, decoded != text else { return false }
                text = decoded
            }
            // Still changing: nobody encodes a real path this often.
            return true
        }
    }

    private static let maxDecodingRounds = 4
    private static let hiddenSeparators = ["/", "\\", ";", "%2f", "%5c", "%3b"]
}
