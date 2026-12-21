//
//  DisclaimerGateView.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Blocking cover that shows the operator notice once after connecting.
//  There is no close button and the swipe-to-dismiss is disabled: the
//  person leaves it only through the confirm button, which records the
//  shown version so it does not return until the operator changes the text.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct DisclaimerGateView: View {
    /// The operator's own words, already picked for the device language.
    let text: String
    /// Records the confirmation and closes the cover.
    let onConfirm: () async -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    Text("disclaimer.title")
                        .font(StudAppFont.title2)
                        .fontWeight(.bold)
                        .foregroundStyle(StudAppColor.accentOnSoft)
                        .accessibilityAddTraits(.isHeader)
                    // The operator text, shown unchanged (verbatim String,
                    // never read as a localization key).
                    Text(verbatim: self.text)
                        .font(StudAppFont.body)
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.xxl)
                .padding(.bottom, Spacing.l)
            }
            StudAppPrimaryButton("disclaimer.confirm", size: .large) {
                await self.onConfirm()
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.m)
            .padding(.bottom, Spacing.l)
            .background(StudAppColor.background)
        }
        .background(StudAppColor.background.ignoresSafeArea())
        // No close affordance: the notice must be confirmed, not dismissed.
        .interactiveDismissDisabled(true)
    }
}

// MARK: - Previews

#Preview("Light") {
    DisclaimerGateView(
        text: "Diese App ist eine Anwendung von Drittanbietern und wird nicht von der Hochschule betrieben.",
        onConfirm: {}
    )
    .preferredColorScheme(.light)
}

#Preview("Dark") {
    DisclaimerGateView(
        text: "Diese App ist eine Anwendung von Drittanbietern und wird nicht von der Hochschule betrieben.",
        onConfirm: {}
    )
    .preferredColorScheme(.dark)
}
