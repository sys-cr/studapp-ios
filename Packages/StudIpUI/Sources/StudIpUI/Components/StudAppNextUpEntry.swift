//
// StudAppNextUpEntry.swift
// StudIpUI / Components
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The lead entry of the upcoming-sessions block: the next session, when it
// starts, where it is. Layouts stack at large text sizes instead of squeezing.
//

import SwiftUI

/// The "next up" entry that opens the upcoming-sessions block; the
/// block around it draws the frame.
public struct StudAppNextUpEntry: View {
    private let heading: LocalizedStringKey
    private let when: String
    private let title: String
    private let time: String
    private let place: String?
    private let colorGroup: Int?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates the entry.
    ///
    /// - Parameters:
    ///   - heading: Short label above, e.g. "Next up".
    ///   - when: Relative start, e.g. "in 25 Min." or "läuft".
    ///   - title: Session or course title.
    ///   - time: Time range.
    ///   - place: Room, when known.
    ///   - colorGroup: Course colour group for the marker; `nil` uses the accent.
    public init(
        heading: LocalizedStringKey,
        when: String,
        title: String,
        time: String,
        place: String?,
        colorGroup: Int?
    ) {
        self.heading = heading
        self.when = when
        self.title = title
        self.time = time
        self.place = place
        self.colorGroup = colorGroup
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            self.stackedLayout(spacing: 2) {
                self.eyebrow
                if self.dynamicTypeSize.isAccessibilitySize == false { Spacer() }
                Text(verbatim: self.when)
            }
            .font(StudAppFont.caption.weight(.heavy))
            .textCase(.uppercase)
            .foregroundStyle(StudAppColor.accentOnSoft)

            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Circle()
                    .fill(StudAppColor.courseGroupColor(self.colorGroup))
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                StudAppHyphenatedText(self.title, size: 20, weight: .bold, relativeTo: .title3)
                    .foregroundStyle(.primary)
            }

            self.stackedLayout(spacing: Spacing.m) { self.details }
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Side by side, stacked at accessibility sizes. A fixed rule rather
    /// than trying both, so text keeps one identity while it grows.
    private func stackedLayout(spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        let layout = self.dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: spacing))
        return layout(content)
    }

    private var eyebrow: some View {
        Text(self.heading)
    }

    @ViewBuilder private var details: some View {
        Text(verbatim: self.time).monospacedDigit()
        if let place, place.isEmpty == false {
            Text(verbatim: place)
        }
    }
}
