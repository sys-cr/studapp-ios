//
//  ScheduleWeekView+Placeholders.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Loading / empty / error placeholder views for ``ScheduleWeekView``.
//  Plain enough that they live well in their own file; the main view
//  file stays under the file-size budget.
//
//  These are non-private (file-level) computed properties so they can
//  be reached from the main struct's `body`; visibility is otherwise
//  scoped within the App target.
//

import StudIpUI
import SwiftUI

extension ScheduleWeekView {
    var loadingPlaceholder: some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            ProgressView()
                .accessibilityLabel(Text("feat.schedule.week.loading.a11y_label"))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var emptyPlaceholder: some View {
        VStack(spacing: Spacing.s) {
            Spacer()
            // Stud.IP schedule icon – same source as the tab bar
            // (`StudAppSymbol.schedule`), tinted to the brand
            // secondary color. Consistency with the other Stud.IP
            // icons in the app's inventory.
            StudAppIcon(.schedule)
                .frame(width: 44, height: 44)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            Text("feat.schedule.week.empty.title")
                .font(StudAppFont.headline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
            Text("feat.schedule.week.empty.body")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    func errorPlaceholder(messageKey: String) -> some View {
        VStack(spacing: Spacing.s) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .studAppSymbolFont(size: 32, weight: .light, relativeTo: .title)
                .foregroundStyle(StudAppColor.dangerOnSurface)
                .accessibilityHidden(true)
            Text("feat.schedule.week.error.title")
                .font(StudAppFont.headline)
            Text(LocalizedStringKey(messageKey))
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
