//
//  StudAppTimeFormat.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared clock-time formatting for event rows, details and widgets.
//

import Foundation

/// Locale-aware clock times ("14:05" in German, "2:05 PM" in US English).
public enum StudAppTimeFormat {
    /// Hour and minute of `date` in the current locale.
    public static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    /// "start–end" clock range, e.g. "10:15–11:45".
    public static func clockRange(from start: Date, to end: Date) -> String {
        "\(self.clock(start))–\(self.clock(end))"
    }
}
