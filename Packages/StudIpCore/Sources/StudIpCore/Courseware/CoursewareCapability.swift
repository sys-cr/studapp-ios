//
//  CoursewareCapability.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Feature flag, limits and id rules of the Courseware reader.
//  `courseware` is a plain flag in the app-connect discovery (no route of
//  its own): without it the app shows nothing and sends no
//  `/courseware-*` request.
//

import Foundation

/// Whether an institution offers the Courseware reader.
public enum CoursewareCapability {
    /// Feature id in the app-connect discovery (contract version 1).
    public static let featureKey = "courseware"

    /// `true` when the discovery announced `courseware`.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }
}

/// Bounds against oversized content (denial of service).
public enum CoursewareLimits {
    /// Largest JSON:API answer accepted; a larger one counts as rejected.
    public static let maxResponseBytes = 5 * 1_024 * 1_024
    /// Blocks shown per page; the rest becomes one fallback row.
    public static let maxBlocksPerPage = 300
    /// Pages kept per tree; the table of contents then ends with the web.
    public static let maxTreeNodes = 2_000
    /// Largest image loaded into a page.
    public static let maxImageBytes: Int64 = 10 * 1_000 * 1_000
    /// Largest audio or video played in the app.
    public static let maxMediaBytes: Int64 = 150 * 1_000 * 1_000
    /// From this size a download on a metered network asks first.
    public static let confirmOnCellularBytes: Int64 = 50 * 1_000 * 1_000
    /// Pages kept in memory per institution.
    public static let maxCachedPages = 30
    /// Lifetime of the unit list of a course.
    public static let unitListLifetime: TimeInterval = 15 * 60
    /// Units asked for per page of the unit list.
    public static let unitPageSize = 50
    /// Units kept per course.
    public static let maxUnits = 500
    /// Entries of a list block (timeline, folder, gallery, cards) shown in
    /// the app; a longer list opens in the web.
    public static let maxListEntries = 300
    /// Pages asked for per page of the tree.
    public static let treePageSize = 200
    /// Length of a unit description in the list.
    public static let maxDescriptionLength = 280
}

/// Id rules. Ids from payloads or links that break them turn the block into
/// a fallback row – no request is ever built from them.
public enum CoursewareIds {
    /// Unit, page, section and block ids: `^[0-9]{1,18}$`, ASCII digits only.
    public static func isValidNumeric(_ id: String) -> Bool {
        let bytes = id.utf8
        return (1 ... 18).contains(bytes.count) && bytes.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
    }

    /// File-ref ids: `^[0-9a-f]{32}$`.
    public static func isValidFileId(_ id: String) -> Bool {
        let bytes = id.utf8
        return bytes.count == 32 && bytes.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }
    }

    /// Course ids as they travel in the web link (`cid`): ASCII letters and
    /// digits only.
    public static func isValidCourseId(_ id: String) -> Bool {
        let bytes = id.utf8
        return (1 ... 64).contains(bytes.count) && bytes.allSatisfy { byte in
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
        }
    }
}

/// Lenient readers for payload values: Stud.IP stores booleans and numbers
/// as strings in some payloads and as JSON values in others.
enum CoursewareValue {
    static func string(_ raw: Any?) -> String? {
        switch raw {
        case let string as String: string
        case let int as Int: String(int)
        case let number as NSNumber: number.stringValue
        default: nil
        }
    }

    /// `true`/`"true"`/`1`/`"1"` → `true`; `false`/`"false"`/`0`/`"0"`/`""` → `false`.
    static func bool(_ raw: Any?) -> Bool? {
        switch raw {
        case let bool as Bool:
            bool
        case let int as Int:
            int != 0
        case let string as String:
            switch string.lowercased() {
            case "true", "1", "yes", "on": true
            case "false", "0", "no", "off", "": false
            default: nil
            }
        default:
            nil
        }
    }

    static func int(_ raw: Any?) -> Int? {
        switch raw {
        case let int as Int: int
        case let double as Double: double.isFinite ? Int(exactly: double.rounded()) : nil
        case let string as String: Int(string)
        default: nil
        }
    }

    static func int64(_ raw: Any?) -> Int64? {
        switch raw {
        case let int as Int: Int64(int)
        case let double as Double: double.isFinite && abs(double) < 9e18 ? Int64(double) : nil
        case let string as String: Int64(string)
        default: nil
        }
    }

    static func double(_ raw: Any?) -> Double? {
        switch raw {
        case let double as Double: double.isFinite ? double : nil
        case let int as Int: Double(int)
        case let string as String: Double(string).flatMap { $0.isFinite ? $0 : nil }
        default: nil
        }
    }

    /// A trimmed plain-text field; HTML is reduced to text.
    static func plain(_ raw: Any?) -> String {
        guard let string = self.string(raw), string.isEmpty == false else { return "" }
        let bounded = string.count > HtmlBodySanitizer.maxInputLength
            ? String(string.prefix(HtmlBodySanitizer.maxInputLength))
            : string
        guard bounded.contains("<") || bounded.contains("&") else {
            return bounded.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return HtmlBodySanitizer.plainText(bounded)
    }
}
