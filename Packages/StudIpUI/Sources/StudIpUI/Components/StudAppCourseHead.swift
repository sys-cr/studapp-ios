//
// StudAppCourseHead.swift
// StudIpUI / Components
//
// Head of a course page in the course colour, with the next session
// attached below it. Text on the colour is black or white, whichever
// reads better on that tone.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI

/// Course head: kind, title and people in the course colour. With an
/// `onOpenDescription` action the whole head opens the description.
public struct StudAppCourseHead: View {
    private let kind: String?
    private let title: String
    private let meta: String?
    private let colorGroup: Int?
    private let descriptionLabel: LocalizedStringKey
    private let onOpenDescription: (() -> Void)?
    private let roundsBottom: Bool

    /// Creates the head.
    ///
    /// - Parameters:
    ///   - kind: Course kind, e.g. "Vorlesung".
    ///   - title: Course title (plain text).
    ///   - meta: One line under the title, e.g. lecturers and semester.
    ///   - colorGroup: Stud.IP colour group; `nil` uses the accent.
    ///   - descriptionLabel: Label of the hint to the description.
    ///   - roundsBottom: `false` when a strip is attached below.
    ///   - onOpenDescription: Opens the description; `nil` when there is none.
    public init(
        kind: String?,
        title: String,
        meta: String?,
        colorGroup: Int?,
        descriptionLabel: LocalizedStringKey,
        roundsBottom: Bool,
        onOpenDescription: (() -> Void)?
    ) {
        self.kind = kind
        self.title = title
        self.meta = meta
        self.colorGroup = colorGroup
        self.descriptionLabel = descriptionLabel
        self.roundsBottom = roundsBottom
        self.onOpenDescription = onOpenDescription
    }

    public var body: some View {
        if let onOpenDescription {
            Button(action: onOpenDescription) { self.content }
                .buttonStyle(.plain)
                .accessibilityHint(self.descriptionLabel)
        } else {
            self.content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                if let kind {
                    Text(verbatim: kind)
                }
                Spacer(minLength: 0)
                if self.onOpenDescription != nil {
                    Text(self.descriptionLabel)
                        .accessibilityHidden(true)
                    Image(systemName: "chevron.right")
                        .studAppSymbolFont(size: 11, weight: .bold, relativeTo: .caption)
                        .accessibilityHidden(true)
                }
            }
            .font(StudAppFont.caption.weight(.bold))
            StudAppHyphenatedText(self.title, size: 24, weight: .bold, relativeTo: .title2)
                .accessibilityAddTraits(.isHeader)
            if let meta, meta.isEmpty == false {
                Text(verbatim: meta).font(StudAppFont.footnote)
            }
        }
        .foregroundStyle(StudAppColor.courseTextColor(self.colorGroup))
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: Radius.sheet,
                bottomLeadingRadius: self.roundsBottom ? Radius.sheet : 0,
                bottomTrailingRadius: self.roundsBottom ? Radius.sheet : 0,
                topTrailingRadius: Radius.sheet,
                style: .continuous
            )
            .fill(StudAppColor.courseGroupColor(self.colorGroup))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The next session of a course, attached below ``StudAppCourseHead``
/// on a light tint of the course colour.
public struct StudAppNextSessionStrip<Place: View>: View {
    private let label: LocalizedStringKey
    private let when: String
    private let date: String
    private let place: Place
    private let colorGroup: Int?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates the strip.
    ///
    /// - Parameters:
    ///   - label: Short label, e.g. "Next session".
    ///   - when: Relative start, e.g. "in 25 min".
    ///   - date: Time range, with the day when it is not today.
    ///   - colorGroup: Stud.IP colour group of the course.
    ///   - place: The room, plain or as ``StudAppPlaceMenu``.
    public init(
        label: LocalizedStringKey,
        when: String,
        date: String,
        colorGroup: Int?,
        @ViewBuilder place: () -> Place
    ) {
        self.label = label
        self.when = when
        self.date = date
        self.place = place()
        self.colorGroup = colorGroup
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 2) {
                self.labelLine
                    .font(StudAppFont.caption.weight(.heavy))
                    .textCase(.uppercase)
                    .foregroundStyle(StudAppColor.textSecondary)
                Text(verbatim: self.date)
                    .font(StudAppFont.headline)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .accessibilityElement(children: .combine)
            self.place
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            UnevenRoundedRectangle(
                bottomLeadingRadius: Radius.sheet,
                bottomTrailingRadius: Radius.sheet,
                style: .continuous
            )
            .fill(StudAppColor.courseGroupColor(self.colorGroup).opacity(0.16))
            .background(
                StudAppColor.backgroundSecondary,
                in: UnevenRoundedRectangle(
                    bottomLeadingRadius: Radius.sheet,
                    bottomTrailingRadius: Radius.sheet,
                    style: .continuous
                )
            )
        }
        .accessibilityElement(children: .contain)
    }

    /// Label and relative start in one text; on two lines at
    /// accessibility sizes.
    @ViewBuilder private var labelLine: some View {
        if self.dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                Text(self.label)
                Text(verbatim: self.when)
            }
        } else {
            Text(self.label) + Text(verbatim: " · " + self.when)
        }
    }
}
