//
//  CoursewareFileLink.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Links in a `text` block to a file of the instance.
//
//  Authors link files of the course in running text – an `<a href>` to
//  the instance's `sendfile.php?…file_id=<id>…` (absolute on the
//  instance's host or relative to it) or to a `file-refs/<id>` address of
//  its JSON:API. Such a link is opened in the app like the file of a
//  download block, not in the browser, and shows the file-type icon of
//  the files area in front of its text.
//
//  The rewriter gives the link the address `studapp-file-link:<id>`,
//  which only the app's link handler understands, and puts a decorative
//  `<img src="studapp-file-icon:<extension>" alt="">` at its start. The
//  web view only allows `data:` images; the app replaces the placeholder
//  with the icon's picture before handing the HTML over.
//

import Foundation

/// A link to a file of the instance inside Courseware text.
public enum CoursewareFileLink {
    /// Scheme of the address a rewritten file link carries.
    public static let scheme = "studapp-file-link"
    /// Scheme of the placeholder `src` of a file link's icon.
    public static let iconScheme = "studapp-file-icon"
    /// Class of a rewritten file link, for the stylesheet.
    public static let linkClass = "studapp-file-link"
    /// Class of a file link's icon, for the stylesheet.
    public static let iconClass = "studapp-file-icon"

    /// The file id of an address the rewriter wrote, or `nil` for any
    /// other address.
    public static func fileId(of url: URL) -> String? {
        guard url.scheme?.lowercased() == self.scheme else { return nil }
        let id = String(url.absoluteString.dropFirst(self.scheme.count + 1))
        return CoursewareIds.isValidFileId(id) ? id : nil
    }

    /// The file id when `href` points at a file of the instance: its
    /// `sendfile.php` with a `file_id`, or a `file-refs/<id>` address of
    /// its JSON:API.
    static func internalFileId(_ href: String, instanceHost: String?) -> String? {
        if let id = CoursewareImageSource.internalFileId(href, instanceHost: instanceHost) { return id }
        guard let components = URLComponents(string: href),
              CoursewareImageSource.isOnInstance(components, address: href, instanceHost: instanceHost)
        else { return nil }
        var parts = components.path.split(separator: "/").map(String.init)
        if parts.last == "content" { parts.removeLast() }
        guard parts.count >= 4, parts[parts.count - 2] == "file-refs",
              parts[parts.count - 3] == "v1", parts[parts.count - 4] == "jsonapi.php"
        else { return nil }
        let id = parts[parts.count - 1]
        return CoursewareIds.isValidFileId(id) ? id : nil
    }

    /// The lower-cased extension of the `file_name` the address names, or
    /// an empty string.
    static func fileExtension(of href: String) -> String {
        let name = URLComponents(string: href)?.queryItems?.first { $0.name == "file_name" }?.value ?? ""
        guard let dot = name.lastIndex(of: ".") else { return "" }
        let ext = name[name.index(after: dot)...].lowercased()
        let allowed = ext.count <= 10 && ext.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return allowed ? ext : ""
    }

    /// Opening tag and icon of a link to a file of the instance, or `nil`
    /// when `href` points elsewhere.
    static func rewrite(href: String, instanceHost: String?) -> (open: String, icon: String)? {
        let address = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = self.internalFileId(address, instanceHost: instanceHost) else { return nil }
        let open = "<a class=\"\(self.linkClass)\" href=\"\(self.scheme):\(id)\">"
        let icon = "<img class=\"\(self.iconClass)\" src=\"\(self.iconScheme):\(self.fileExtension(of: address))\" "
            + "alt=\"\" aria-hidden=\"true\">"
        return (open, icon)
    }
}
