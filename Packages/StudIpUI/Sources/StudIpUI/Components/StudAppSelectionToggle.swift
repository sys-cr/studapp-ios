//
//  StudAppSelectionToggle.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Circular check/uncheck indicator used on the leading edge of list
//  rows while the list is in multi-select edit mode. Brand-tinted
//  when selected, secondary when not. Pure presentation – the parent
//  row owns the tap state and the accessibility label (the toggle
//  itself is `.accessibilityHidden(true)` so VoiceOver doesn't read
//  the indicator separately from the row content).
//

import SwiftUI

/// Multi-select indicator for list rows.
public struct StudAppSelectionToggle: View {
    private let isSelected: Bool

    /// Creates the indicator for the given selection state.
    public init(isSelected: Bool) {
        self.isSelected = isSelected
    }

    /// A filled checkmark when selected, an empty circle otherwise.
    public var body: some View {
        Image(systemName: self.isSelected ? "checkmark.circle.fill" : "circle")
            .studAppSymbolFont(size: 22, weight: .regular, relativeTo: .title2)
            .foregroundStyle(self.isSelected ? StudAppColor.brand : StudAppColor.textSecondary)
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("Unselected / Selected") {
    HStack(spacing: Spacing.l) {
        StudAppSelectionToggle(isSelected: false)
        StudAppSelectionToggle(isSelected: true)
    }
    .padding()
}

#Preview("Dark") {
    HStack(spacing: Spacing.l) {
        StudAppSelectionToggle(isSelected: false)
        StudAppSelectionToggle(isSelected: true)
    }
    .padding()
    .preferredColorScheme(.dark)
}
