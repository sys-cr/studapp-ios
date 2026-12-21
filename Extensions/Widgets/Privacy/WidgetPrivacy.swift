//
// WidgetPrivacy.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Privacy helper for the widget views. Focuses on
// color-group resolution (course color as a visual anchor) and default
// fallbacks for missing fields.
//

import StudIpUI
import SwiftUI

enum WidgetPrivacy {
    /// Maps a Stud.IP colour group (0–8) to the same colour the app uses.
    /// On `nil` or any other value → neutral gray (no brand leak without
    /// data).
    static func colorDot(for group: Int?) -> Color {
        guard let group, (0 ... 8).contains(group) else { return .secondary }
        return StudAppColor.courseGroupColor(group)
    }
}
