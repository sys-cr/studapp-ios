//
// StudAppColorGroupPicker.swift
// StudIpUI / Components
//
// The nine Stud.IP colour groups in the active scheme's course tones, as
// round swatches. The selected one carries a check mark, not only a ring,
// so it never depends on colour alone.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI

/// Picks one of Stud.IP's colour groups (0 … 8).
public struct StudAppColorGroupPicker: View {
    private let selected: Int?
    private let label: (Int) -> Text
    private let onSelect: (Int) -> Void

    /// Creates the picker.
    ///
    /// - Parameters:
    ///   - selected: Current group, `nil` when unknown.
    ///   - label: Spoken name of a group.
    ///   - onSelect: Called with the chosen group.
    public init(selected: Int?, label: @escaping (Int) -> Text, onSelect: @escaping (Int) -> Void) {
        self.selected = selected
        self.label = label
        self.onSelect = onSelect
    }

    private let columns = [GridItem(.adaptive(minimum: 56), spacing: Spacing.m)]

    public var body: some View {
        LazyVGrid(columns: self.columns, spacing: Spacing.m) {
            ForEach(0 ..< 9, id: \.self) { group in
                Button { self.onSelect(group) } label: { self.swatch(group) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(self.label(group))
                    .accessibilityAddTraits(group == self.selected ? .isSelected : [])
                    .accessibilityIdentifier("course.color.option.\(group)")
            }
        }
    }

    private func swatch(_ group: Int) -> some View {
        ZStack {
            Circle().fill(StudAppColor.courseGroupColor(group))
            if group == self.selected {
                Circle().strokeBorder(StudAppColor.accentOnSoft, lineWidth: 3).padding(-5)
                Image(systemName: "checkmark")
                    .studAppSymbolFont(size: 18, weight: .bold, relativeTo: .body)
                    .foregroundStyle(StudAppColor.courseTextColor(group))
            }
        }
        .frame(width: 48, height: 48)
        .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
        .contentShape(Circle())
    }
}
