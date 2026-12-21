//
//  SessionTiming.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  When a session starts, in the words the overview and the course page
//  use: "läuft", a relative start today, or the day for later ones.
//

import Foundation
import StudIpCore

enum SessionTiming {
    /// Weekday and date – "Mo., 2. Juni" (de), "Mon, Jun 2" (en).
    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return formatter
    }()

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    /// "Happening now", a relative start today, or the day for later ones.
    static func whenText(for event: Event, now: Date) -> String {
        if event.start <= now, event.end > now {
            return String(localized: "feat.events.detail.ongoing")
        }
        if Calendar.current.isDate(event.start, inSameDayAs: now) {
            return self.relativeFormatter.localizedString(for: event.start, relativeTo: now)
        }
        return self.dayFormatter.string(from: event.start)
    }
}
