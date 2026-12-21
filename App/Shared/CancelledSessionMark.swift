//
//  CancelledSessionMark.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The "cancelled" mark for sessions Stud.IP lists as cancelled. Icon,
//  colour and word together, so the status never rests on colour alone.
//

import StudIpUI
import SwiftUI

struct CancelledSessionMark: View {
    var body: some View {
        Label {
            Text("feat.events.cancelled")
        } icon: {
            Image(systemName: "xmark.circle.fill")
                .accessibilityHidden(true)
        }
        .font(StudAppFont.footnote.weight(.semibold))
        .foregroundStyle(StudAppColor.dangerOnSurface)
    }

    /// Spoken prefix for combined row labels.
    static var spokenPrefix: String {
        String(localized: "feat.events.cancelled")
    }
}
