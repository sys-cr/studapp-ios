//
//  WidgetCard.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Container for the blocks of the overview and the course detail: a small
//  heading above a block that carries the content. The block has the thin
//  Aurora rim; nothing sits in front of the heading. Tappable as a whole
//  when it leads somewhere.
//
//  Constraints:
//     – one combined VoiceOver element when tappable, heading trait otherwise
//     – status (badge) always as shape + colour + text
//     – works on 375 pt; the heading wraps at accessibility sizes
//

import SwiftUI

/// Heading plus framed block for a Home or course widget.
///
/// Usage:
/// ```swift
/// WidgetCard(title: "feat.home.today.title", badge: "3", onTap: { selectTab(.termine) }) {
///     ForEach(events) { event in TodayWidgetRow(event: event) }
/// }
/// ```
public struct WidgetCard<Content: View>: View {
    private let title: LocalizedStringKey
    private let badge: String?
    private let emphasized: Bool
    private let onTap: (() -> Void)?
    private let onHeaderTap: (() -> Void)?
    private let content: () -> Content

    /// Creates a card with a heading, an optional badge and tap action, and the content.
    /// `emphasized` draws the stronger rim of the block that leads the screen.
    /// `onHeaderTap` makes only the heading a button, for cards whose rows
    /// are buttons of their own.
    public init(
        title: LocalizedStringKey,
        badge: String? = nil,
        emphasized: Bool = false,
        onTap: (() -> Void)? = nil,
        onHeaderTap: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.badge = badge
        self.emphasized = emphasized
        self.onTap = onTap
        self.onHeaderTap = onHeaderTap
        self.content = content
    }

    /// The card, wrapped in a button when `onTap` is set.
    public var body: some View {
        if let onTap {
            Button(action: onTap) { self.layout }
                .buttonStyle(WidgetCardPressedStyle())
                .accessibilityElement(children: .combine)
        } else {
            // No card-level tap → plain container, so inner buttons (the
            // tappable rows of the course-detail announcements widget, the
            // mensa controls) receive their taps.
            self.layout
        }
    }

    private var layout: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            self.header
            self.content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Spacing.m)
                .padding(.horizontal, Spacing.l)
                .studAppAuroraRim(strong: self.emphasized)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: - Header

    @ViewBuilder private var header: some View {
        if let onHeaderTap {
            // A heading on its own is shorter than a finger. The extra
            // height goes above it, so the heading stays next to its block.
            Button(action: onHeaderTap) {
                self.headerRow(showsChevron: true)
                    .frame(minHeight: HitTarget.minimum, alignment: .bottom)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        } else {
            self.headerRow(showsChevron: self.onTap != nil)
        }
    }

    private func headerRow(showsChevron: Bool) -> some View {
        StudAppSectionHeader(self.title, badge: self.badge, showsChevron: showsChevron)
    }
}

// MARK: - Section header

/// The heading row above a block: the heading, an optional count and, for a
/// block that opens a destination, a chevron. Used by ``WidgetCard`` and by
/// blocks that bring their own surface, such as the Blubber tile.
public struct StudAppSectionHeader: View {
    private let title: LocalizedStringKey
    private let badge: String?
    private let showsChevron: Bool

    /// Creates the heading row.
    public init(_ title: LocalizedStringKey, badge: String? = nil, showsChevron: Bool = false) {
        self.title = title
        self.badge = badge
        self.showsChevron = showsChevron
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            StudAppSectionHeading(self.title)
                .accessibilityValue(Text(verbatim: self.badge ?? ""))
            if let badge {
                WidgetCardCountBadge(text: badge)
            }
            if self.showsChevron {
                Image(systemName: "chevron.right")
                    .studAppSymbolFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Spacing.xs)
        .contentShape(Rectangle())
    }
}

// MARK: - Section heading

/// The small heading above a block or a group of tiles.
public struct StudAppSectionHeading: View {
    private let title: LocalizedStringKey

    /// Creates a heading.
    public init(_ title: LocalizedStringKey) {
        self.title = title
    }

    public var body: some View {
        Text(self.title)
            .font(StudAppFont.lato(size: 13, weight: .bold))
            .foregroundStyle(StudAppColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Count badge

/// Compact count badge for the right edge of a `WidgetCard` header.
/// Visual treatment mirrors `StudAppHeaderActionMenu`'s trigger
/// bubble: light mode = brand-filled circle with white number; dark
/// mode = white-filled circle with black number. A plain circle keeps
/// focus on the row content the badge summarises.
private struct WidgetCardCountBadge: View {
    let text: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(verbatim: self.text)
            .font(StudAppFont.footnote.weight(.bold))
            .foregroundStyle(self.colorScheme == .dark ? Color.black : Color.white)
            .padding(.horizontal, 7)
            .frame(minWidth: 22, minHeight: 22)
            .background(
                Circle()
                    .fill(self.colorScheme == .dark
                        ? Color.white.opacity(0.9)
                        : StudAppColor.brand)
            )
            // Spoken as the value of the heading.
            .accessibilityHidden(true)
    }
}

// MARK: - Pressed style

/// Subtle press effect on the card. Respects `accessibilityReduceMotion`.
private struct WidgetCardPressedStyle: ButtonStyle {
    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !self.reduceMotion ? 0.98 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(
                self.reduceMotion ? .none : .easeOut(duration: 0.15),
                value: configuration.isPressed
            )
    }
}

// MARK: - Previews

#if DEBUG

    #Preview("Widget – Single") {
        WidgetCard(
            title: "Nächste Termine",
            badge: "3",
            onTap: {}
        ) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("10:00  Vorlesung Informatik 1")
                Text("14:00  Übung Lineare Algebra")
                Text("16:00  Klausur-Vorbereitung")
            }
            .font(StudAppFont.subheadline)
            .foregroundStyle(StudAppColor.textSecondary)
        }
        .padding()
    }

    #Preview("Widget – No Tap") {
        WidgetCard(
            title: "Ankündigungen"
        ) {
            Text("Derzeit keine Ankündigungen")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .padding()
    }

    #Preview("Widget – Dark") {
        WidgetCard(
            title: "Aktueller Kurs",
            onTap: {}
        ) {
            Text("Informatik 1 – Vorlesung")
                .font(StudAppFont.body)
                .fontWeight(.semibold)
        }
        .padding()
        .preferredColorScheme(.dark)
    }

#endif
