//
// StudAppWidgetBundle.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// `@main` entry for the widget extension. Lists all
// widgets exposed by the bundle.
//
// Important: a developer attaches this file to the `StudAppWidgets`
// target when creating the widget extension target in Xcode (NOT in the
// main-app target). See `README.md`.
//

import SwiftUI
import WidgetKit

@main
struct StudAppWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextEventWidget()
        // Future widgets:
        // WeeklyOverviewWidget – large, weekly overview
        // NextEventLockScreenWidget – accessoryRectangular + accessoryCircular
    }
}
