//
//  AllowedMimeTypes.swift
//  StudIpCore / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  MIME-type allowlist for the upload path.
//
//  Background: Stud.IP server-side accepts a wide range of MIME types –
//  we additionally narrow that on the client to prevent executable or
//  dangerous formats from being uploaded via the app. Server authority
//  remains the final decision – the allowlist is defense-in-depth, not
//  a replacement.
//

import Foundation

/// Defense-in-depth allowlist for upload MIME types.
///
/// Intentionally narrow so executable formats (`application/x-executable`,
/// `application/x-msdownload`, `application/zip` with macros, …) never
/// reach the server in the first place.
public enum AllowedMimeTypes {
    /// Exact MIME strings that are always allowed.
    public static let exact: Set<String> = [
        "application/pdf",
        "application/msword", // .doc
        "application/vnd.ms-excel", // .xls
        "application/vnd.ms-powerpoint", // .ppt
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document", // .docx
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", // .xlsx
        "application/vnd.openxmlformats-officedocument.presentationml.presentation", // .pptx
        "application/vnd.oasis.opendocument.text", // .odt
        "application/vnd.oasis.opendocument.spreadsheet", // .ods
        "application/vnd.oasis.opendocument.presentation", // .odp
        "text/plain",
        "text/csv",
        "text/markdown"
    ]

    /// Prefixes that cover an entire MIME family.
    public static let prefixes: [String] = [
        "image/", // image/jpeg, image/png, image/heic, image/gif, image/webp …
        "audio/", // audio/mpeg, audio/wav, … (for voice notes)
        "video/" // video/mp4, video/quicktime – lecture recordings
    ]

    /// Members of an allowed family that can carry scripts.
    static let refused: Set<String> = ["image/svg+xml"]

    /// Returns `true` if the MIME type is allowed in upload.
    ///
    /// Case-insensitive comparison (RFC 2045 §5.1: MIME types are case-
    /// insensitive for type/subtype). Empty strings and non-MIME-formatted
    /// strings (`""`, `"foo"`) are rejected.
    public static func isAllowed(_ mimeType: String) -> Bool {
        let normalized = mimeType.lowercased()
        guard normalized.contains("/") else { return false }
        guard self.refused.contains(normalized) == false else { return false }
        if self.exact.contains(normalized) { return true }
        return self.prefixes.contains(where: { normalized.hasPrefix($0) })
    }
}
