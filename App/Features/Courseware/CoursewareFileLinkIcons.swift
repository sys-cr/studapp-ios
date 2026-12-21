//
//  CoursewareFileLinkIcons.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Links to files of the instance inside Courseware text: the file-type
//  icon of the files area in front of the link text, and the tap that
//  opens the file in the app. The web view only allows `data:` images, so
//  each icon placeholder (`studapp-file-icon:<extension>`) is replaced by
//  the icon drawn as a PNG – the type comes from the extension of the
//  file name in the link. The icon is decorative (`alt=""`); VoiceOver
//  reads the link text.
//

import StudIpCore
import StudIpUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum CoursewareFileLinkIcons {
    private struct Key: Hashable {
        let bucket: FileTypeBucket
        let isDark: Bool
        let scale: CGFloat
    }

    private static var cache: [Key: String] = [:]

    /// `html` with every icon placeholder replaced by its picture.
    static func filled(_ html: String, colorScheme: ColorScheme, scale: CGFloat) -> String {
        let marker = "src=\"\(CoursewareFileLink.iconScheme):"
        guard html.contains(marker) else { return html }
        var output = ""
        var rest = Substring(html)
        while let start = rest.range(of: marker) {
            output += rest[..<start.lowerBound]
            guard let end = rest[start.upperBound...].firstIndex(of: "\"") else {
                rest = rest[start.lowerBound...]
                break
            }
            let ext = String(rest[start.upperBound ..< end])
            let address = self.address(
                mimeType: self.mimeType(forExtension: ext),
                colorScheme: colorScheme,
                scale: scale
            )
            output += "src=\"\(address ?? "")\""
            rest = rest[rest.index(after: end)...]
        }
        return output + rest
    }

    /// The MIME type the files area would show for a file with this
    /// extension; unknown extensions get the generic icon.
    nonisolated static func mimeType(forExtension ext: String) -> String {
        guard ext.isEmpty == false else { return "application/octet-stream" }
        return UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
    }

    /// The opener's request for a tapped link, or `nil` for any other link.
    nonisolated static func request(for url: URL) -> CoursewareFileRequest? {
        guard let fileId = CoursewareFileLink.fileId(of: url) else { return nil }
        // The kind follows the file's MIME type once its metadata is read.
        return CoursewareFileRequest(fileId: fileId, title: "", kind: nil)
    }

    private static func address(mimeType: String, colorScheme: ColorScheme, scale: CGFloat) -> String? {
        let key = Key(bucket: FileTypeBucket.from(mimeType: mimeType), isDark: colorScheme == .dark, scale: scale)
        if let cached = self.cache[key] { return cached }
        let renderer = ImageRenderer(
            content: StudAppFileTypeIcon(mimeType: mimeType, style: .listRow)
                .environment(\.colorScheme, colorScheme)
        )
        renderer.scale = scale
        guard let data = renderer.uiImage?.pngData() else { return nil }
        let address = "data:image/png;base64,\(data.base64EncodedString())"
        self.cache[key] = address
        return address
    }
}
