//
// WidgetSharedStore.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Read adapter for the app-group data exchange between the main app and
// the widget extension. The main app (`WidgetAppGroupWriter`) writes a small
// JSON blob plus a write timestamp after each schedule sync; the widget reads
// them on timeline refresh. Keys and wire shape must match the writer.
//

import Foundation
#if canImport(WidgetKit)
    import WidgetKit
#endif

/// App-group identifier. MUST be active as a capability in the
/// entitlements of **both** targets (main app + widget extension).
public enum WidgetAppGroup {
    /// The app group of this build (`STUDAPP_APP_GROUP` in Config/Signing.xcconfig).
    public static let suite = Bundle.main.object(forInfoDictionaryKey: "StudAppAppGroup") as? String
        ?? "group.de.studapp2.open"
    public static let nextEventsKey = "widget.next_events"
    /// When the main app last published events. Drives the stale state.
    public static let lastWriteAtKey = "widget.last_write_at"
}

/// Wire-format-stable event snapshot. The main app writes this type as
/// JSON; the widget reads it. Deliberately flat – no Core Data, no
/// reference-type mapping, no Foundation edge cases.
public struct WidgetEventSnapshot: Codable, Hashable, Sendable {
    public let courseTitle: String
    public let startDate: Date
    public let endDate: Date
    /// Room label – intentionally optional; some events have no room.
    public let location: String?
    /// Stud.IP colour group (0–8) for visual identification. `nil` ≡
    /// neutral gray.
    public let colorGroup: Int?

    public init(
        courseTitle: String,
        startDate: Date,
        endDate: Date,
        location: String? = nil,
        colorGroup: Int? = nil
    ) {
        self.courseTitle = courseTitle
        self.startDate = startDate
        self.endDate = endDate
        self.location = location
        self.colorGroup = colorGroup
    }
}

/// Read-only adapter around the app-group defaults, called from
/// NextEventProvider during timeline generation.
public enum WidgetSharedStore {
    /// Reads the next events from the shared UserDefaults. Returns an
    /// empty array if nothing is stored or the data can't be decoded.
    public static func loadNextEvents() -> [WidgetEventSnapshot] {
        guard let defaults = UserDefaults(suiteName: WidgetAppGroup.suite) else {
            return []
        }
        guard let data = defaults.data(forKey: WidgetAppGroup.nextEventsKey) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([WidgetEventSnapshot].self, from: data)) ?? []
    }

    /// When the main app last published events, or `nil` if it never did.
    public static func loadLastWriteAt() -> Date? {
        UserDefaults(suiteName: WidgetAppGroup.suite)?.object(forKey: WidgetAppGroup.lastWriteAtKey) as? Date
    }
}
