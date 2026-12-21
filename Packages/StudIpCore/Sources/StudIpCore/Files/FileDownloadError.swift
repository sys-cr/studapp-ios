//
// FileDownloadError.swift
// StudIpCore / Files
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Error types for file downloads.
//

import Foundation

/// Error mapping for FileDownloadService.
public enum FileDownloadError: Error, Equatable, Sendable {
    /// Server marked the file `is-downloadable = false`. Server authority
    /// forbids the download – the UI must hide the button.
    case notDownloadable

    /// `FileRef.downloadUrl` is `nil` or fails to parse into a valid
    /// `URL`. Happens on schema drift or with server-side non-downloadable
    /// files.
    case noDownloadUrl

    /// Transport error (offline, DNS, ATS block).
    case transport(String)

    /// HTTP status outside 2xx.
    case httpError(status: Int)

    /// Local filesystem problem (no space, sandbox restriction, move
    /// failure).
    case localStorage(String)

    /// Server returned HTML instead of the expected file. Trigger for the
    /// HTML-trap validation in FileDownloadService. Occurs when the auth
    /// header is missing or expired and Stud.IP's `/sendfile.php` redirects
    /// to the login page; the HTML bytes are **not** cached as a file.
    /// User action: log in again or retry.
    case notAuthenticated

    /// The server wrote its own PHP warnings in front of the file and the
    /// rest of the body is not the complete file (see
    /// `ServerOutputPreamble`). Nothing is cached; the web, which serves
    /// the file through `sendfile.php`, still shows it.
    case serverOutput
}
