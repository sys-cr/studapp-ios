//
//  MensaSourceNotice.swift
//  App / Features / Home
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Footer of the mensa tile and the week view: names OpenMensa as the
//  source of the menu with a link to openmensa.org, and – only
//  when an outdated copy is shown because OpenMensa could not be reached –
//  when that copy was fetched.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct MensaSourceNotice: View {
    /// Where the source link points.
    static let sourceURL = URL.assert("https://openmensa.org")
    /// Label of the source link.
    static let labelKey: LocalizedStringKey = "feat.mensa.source.label"

    /// Fetch time of an outdated copy on screen; `nil` hides the hint.
    let staleAsOf: Date?

    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Button {
                // External browser, like every other outside link; checked
                // again before opening, defence in depth.
                if ExternalLinkSanitizer.isSafe(Self.sourceURL) {
                    self.openURL(Self.sourceURL)
                }
            } label: {
                Text(Self.labelKey)
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .frame(minHeight: HitTarget.minimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isLink)
            .accessibilityHint("feat.settings.hochschule.row.a11y_hint")

            Spacer(minLength: 0)

            if let staleAsOf {
                Text(Self.staleLabel(asOf: staleAsOf))
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    /// "Stand: 11:42" for today, otherwise with the date.
    static func staleLabel(asOf: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        var style: Date.FormatStyle = calendar.isDate(asOf, inSameDayAs: now)
            ? .dateTime.hour().minute()
            : .dateTime.day().month(.abbreviated).hour().minute()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if let locale = calendar.locale { style.locale = locale }
        let time = asOf.formatted(style)
        return String(localized: "feat.mensa.stale_as_of \(time)")
    }
}
