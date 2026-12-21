// StudAppLoadingIndicator.swift
// StudIpUI
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Loading-state component – `ProgressView` + localized companion text.
// Mandatory state per list view.
// Icon + text combination: status never via color or spinner
// animation alone – the text tells VoiceOver users what is happening.
// Reduce Motion is covered by the system (`ProgressView` reduces motion
// automatically when the setting is on).

import SwiftUI

/// Loading state for lists, detail sheets, and full screens.
/// API parallel to StudAppEmptyState and StudAppErrorState – all three
/// are dropped interchangeably into a common `Group { switch ... }` in
/// feature modules (e.g. CoursesView).
public struct StudAppLoadingIndicator: View {
    private let title: LocalizedStringKey
    private let a11yLabel: LocalizedStringKey

    /// - Parameters:
    /// - title: Companion text under the spinner. Briefly explains what is loading.
    /// - a11yLabel: VoiceOver label for the whole component. Default: same
    /// text as `title`. A custom string is useful when screen readers
    /// need more context than sighted users.
    public init(
        title: LocalizedStringKey,
        a11yLabel: LocalizedStringKey? = nil
    ) {
        self.title = title
        self.a11yLabel = a11yLabel ?? title
    }

    /// A brand spinner with the title below it.
    public var body: some View {
        VStack(spacing: Spacing.l) {
            // Brand spinner: ProgressView in an aurora-soft disc. The
            // spinner is tinted with the brand accent so it stands out
            // against the pale disc and visually ties the wait to other
            // brand spots (empty-state icon, WidgetCard header). Disc size
            // 88 pt, matching the empty-state icon.
            ProgressView()
                .controlSize(.large)
                .tint(StudAppColor.brand)
                .frame(width: 88, height: 88)
                .background(StudAppColor.accentSoft, in: Circle())
            Text(self.title)
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(self.a11yLabel))
    }
}

// MARK: - Previews

#Preview("Default") {
    StudAppLoadingIndicator(title: "Lade Kurse …")
}

#Preview("Dark") {
    StudAppLoadingIndicator(title: "Lade Kurse …")
        .preferredColorScheme(.dark)
}

#Preview("Accessibility XXL") {
    StudAppLoadingIndicator(title: "Lade Kurse …")
        .environment(\.dynamicTypeSize, .accessibility3)
}
