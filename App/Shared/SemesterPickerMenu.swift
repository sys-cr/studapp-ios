//
//  SemesterPickerMenu.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Brand-tinted pill that opens a menu of semesters. Shared by the
//  course list and the timetable.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Semester pill with a menu of plain buttons, sorted by start date. The
/// selected semester gets a checkmark, the server's current semester a
/// localized "(current)" tag.
///
/// Deliberate choice against `Picker` inside `Menu`: SwiftUI's picker with
/// HStack options triggers two runtime warnings on iOS 17
/// (`UIContextMenuInteraction updateVisibleMenuWithBlock` + a
/// `_UIReparentingView` subview fault) when an async side effect writes the
/// selection during the menu lifecycle. Plain buttons have no lifecycle
/// conflict.
struct SemesterPickerMenu: View {
    let semesters: [Semester]
    let selectedSemesterId: String?
    let a11yLabel: LocalizedStringKey
    let a11yHint: LocalizedStringKey
    let onSelect: @Sendable (String) async -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let sorted = self.semesters.sorted(by: Semester.chronological)
        let activeId = self.selectedSemesterId ?? ""
        let activeTitle = sorted.first(where: { $0.id == activeId })?.title
            ?? sorted.first?.title
            ?? ""
        return Menu {
            ForEach(sorted, id: \.id) { semester in
                Button {
                    Task { await self.onSelect(semester.id) }
                } label: {
                    Text(verbatim: Self.menuOptionLabel(for: semester))
                    if semester.id == activeId {
                        Image(systemName: "checkmark")
                            .accessibilityHidden(true)
                    }
                }
            }
        } label: {
            self.pill(title: activeTitle)
        }
        .menuStyle(.borderlessButton)
        // Menus would inherit the tab's brand tint and turn purple;
        // `.tint(Color.primary)` keeps text + chevron black/white while the
        // pill and border carry the branding.
        .tint(Color.primary)
        .accessibilityLabel(self.a11yLabel)
        .accessibilityValue(Text(verbatim: activeTitle))
        .accessibilityHint(self.a11yHint)
    }

    private func pill(title: String) -> some View {
        HStack(spacing: Spacing.xs) {
            // Stud.IP's own schedule icon – consistent brand iconography
            // across course / semester affordances.
            StudAppIcon(.schedule)
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            // Wraps between words instead of ending in "…", so the
            // semester stays readable at large text sizes.
            StudAppWordSafeText(verbatim: title) { scale in
                StudAppFont.lato(size: 15 * scale, weight: .semibold, relativeTo: .subheadline)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: Spacing.xs)
            Image(systemName: "chevron.up.chevron.down")
                .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                .accessibilityHidden(true)
        }
        // `.primary` text on the `accentSoft` pill with a brand-tinted
        // border: brand purple text on dark `accentSoft` would miss the
        // 4.5:1 contrast target.
        .foregroundStyle(.primary)
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(minHeight: HitTarget.minimum)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // `accentSoft` instead of a material: in dark mode the material
        // loses so much saturation that the pill barely separates from
        // the background.
        .background { self.pillBackground }
    }

    /// A capsule while the title takes one line; at accessibility sizes,
    /// where it may wrap, a rounded rectangle, whose corners leave the
    /// lines room.
    @ViewBuilder
    private var pillBackground: some View {
        if self.dynamicTypeSize.isAccessibilitySize {
            Self.filledOutline(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        } else {
            Self.filledOutline(Capsule())
        }
    }

    private static func filledOutline(_ shape: some InsettableShape) -> some View {
        shape.fill(StudAppColor.accentSoft)
            .overlay(shape.strokeBorder(StudAppColor.brand.opacity(0.40), lineWidth: 0.5))
    }

    /// Menu option label with a "(current)" marker after the server's
    /// `isCurrent` semester. A single string, because menu item labels only
    /// render flat content reliably.
    private static func menuOptionLabel(for semester: Semester) -> String {
        guard semester.isCurrent else { return semester.title }
        let marker = String(localized: "feat.courses.semester.current_marker")
        return "\(semester.title) \(marker)"
    }
}
