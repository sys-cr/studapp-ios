// DeltaSyncFilter.swift
// StudIpCore / Sync
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Shared helper for building the `?filter[updated_since]=…` query
// parameter used by the per-resource sync services
// (`AnnouncementSyncService`, `EventSyncService`, `FileRefSyncService`,
// …). Centralizing the ISO8601 formatting + the conventional filter
// key keeps the wire format consistent across resources and gives
// tests a single, pure-functional surface to hit .

import Foundation

/// Stateless namespace for the delta-sync filter conventions.
public enum DeltaSyncFilter {
    /// Stud.IP's query-string key for the "updated since" filter.
    /// Centralized so the filter name is identical across resources
    /// renaming the constant migrates every call site at once.
    public static let queryKey = "updated_since"

    /// ISO8601 formatter shared by every sync service. Singleton: the
    /// formatter is thread-safe and free-standing, so a single
    /// instance avoids the surprisingly-expensive `DateFormatter`
    /// construction on every sync round.
    public static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    /// Builds a `filters` dictionary for `JsonApiClient.paginate(...)`.
    /// Returns `[:]` (empty filter) on the first run so Stud.IP
    /// delivers the full resource set.
    /// - Parameter stamp: Previous `lastSuccessAt`, or `nil` on the
    /// first run / when delta sync is opted out.
    public static func filters(forStamp stamp: Date?) -> [String: String] {
        guard let stamp else { return [:] }
        // Floor to the second first: the formatter rounds, so a run started
        // at …:31.6 went out as …:32 and a row changed in the rest of that
        // second was never fetched (found by `DeltaSyncPropertyTests`).
        let floored = Date(timeIntervalSince1970: stamp.timeIntervalSince1970.rounded(.down))
        return [Self.queryKey: Self.iso8601.string(from: floored)]
    }

    /// Detects the `JsonApiError` that Stud.IP emits when the
    /// `updated_since` filter is not implemented on this server.
    /// Stud.IP 6.2 returns `400 Filter parameter updated_since is not
    /// allowed.`; we match `400` plus a case-insensitive occurrence of
    /// the filter key in `title` / `detail` / `code`.
    public static func isUpdatedSinceRejection(_ error: Error) -> Bool {
        guard let apiError = error as? JsonApiError else { return false }
        guard apiError.status == 400 else { return false }
        let haystack = [apiError.title, apiError.detail, apiError.code]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        return haystack.contains(Self.queryKey)
    }
}
