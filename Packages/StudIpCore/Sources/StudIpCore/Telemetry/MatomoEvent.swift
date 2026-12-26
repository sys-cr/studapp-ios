//
// MatomoEvent.swift
// StudIpCore / Telemetry
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Strongly typed event taxonomy for the Matomo telemetry.
//
// The event taxonomy defines exactly 9 permitted events. We model them
// as enum cases, so the compiler forbids tracking arbitrary strings –
// any new event needs its own privacy review.
//
// **Never** in events: user sub, student number, filename, course ID,
// message content, search term, IP, device fingerprint. The enum API
// enforces this discipline: where a dimension is allowed, it is a typed
// argument (e.g. FileType), not a free string.
//

import Foundation

/// Permitted MIME / file type as a tracking dimension. No free string –
/// we map MIME types into a small bucket list and **never** write the
/// filename.
public enum MatomoFileType: String, Hashable, Sendable, CaseIterable {
    case pdf
    case docx
    case xlsx
    case pptx
    case image
    case video
    case audio
    case archive
    case other

    /// Maps a MIME type onto the matching bucket. Unknown MIME types
    /// fall through to `other`.
    public static func from(mimeType: String) -> MatomoFileType {
        let mime = mimeType.lowercased()
        if mime == "application/pdf" { return .pdf }
        return self.officeType(of: mime) ?? self.mediaType(of: mime) ?? .other
    }

    private static func officeType(of mime: String) -> MatomoFileType? {
        if mime.contains("word") { return .docx }
        if mime.contains("excel") || mime.contains("spreadsheet") { return .xlsx }
        if mime.contains("powerpoint") || mime.contains("presentation") { return .pptx }
        return nil
    }

    private static func mediaType(of mime: String) -> MatomoFileType? {
        if mime.hasPrefix("image/") { return .image }
        if mime.hasPrefix("video/") { return .video }
        if mime.hasPrefix("audio/") { return .audio }
        if mime.contains("zip") || mime.contains("compressed") { return .archive }
        return nil
    }
}

/// The exactly 9 permitted events. A new event needs its own privacy
/// review.
public enum MatomoEvent: Hashable, Sendable {
    // MARK: App lifecycle

    /// Active user (DAU/MAU). On the `scenePhase == .active` transition.
    case appOpen
    /// Session length (delta to `appOpen`). On `scenePhase == .background`.
    case appBackground

    // MARK: Feature usage

    /// Course list shown.
    case coursesListViewed
    /// Course detail shown.
    case coursesDetailViewed
    /// Files list shown.
    case filesListViewed
    /// File downloaded – bucket dimension `file_type`.
    case filesDownloaded(MatomoFileType)
    /// File uploaded – bucket dimension `file_type`.
    /// Never filenames – only the MIME bucket goes out.
    case filesUploaded(MatomoFileType)
    /// Search triggered.
    case searchPerformed
    /// Messages list shown.
    case messagingListViewed

    // MARK: - Wire shape

    /// Matomo tracking-API representation: `(category, action, name?)`.
    /// `name` is the extra dimension (e.g. `file_type`).
    /// Never free strings – `name` comes only from controlled allowlists.
    public var wire: (category: String, action: String, name: String?) {
        switch self {
        case .appOpen: ("App", "open", nil)
        case .appBackground: ("App", "background", nil)
        case .coursesListViewed: ("Courses", "list_viewed", nil)
        case .coursesDetailViewed: ("Courses", "detail_viewed", nil)
        case .filesListViewed: ("Files", "list_viewed", nil)
        case let .filesDownloaded(fileType): ("Files", "downloaded", fileType.rawValue)
        case let .filesUploaded(fileType): ("Files", "uploaded", fileType.rawValue)
        case .searchPerformed: ("Search", "performed", nil)
        case .messagingListViewed: ("Messaging", "list_viewed", nil)
        }
    }
}

/// Custom dimensions from the SDK configuration (cd1 + cd2).
/// Sent with every event, not unique per event type.
public struct MatomoDimensions: Hashable, Sendable {
    /// `cd1 = org_id`: the site address (host and base path), so it names the
    /// university.
    public let orgId: String?
    /// `cd2 = app_version` (bundle short version, e.g. `2.0.0`).
    public let appVersion: String

    /// Creates the custom dimensions attached to every event.
    public init(orgId: String?, appVersion: String) {
        self.orgId = orgId
        self.appVersion = appVersion
    }
}
