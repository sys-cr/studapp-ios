//
//  StudAppPickerButton.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sheet-opening picker – same SubBar slot as `StudAppSegmented`, but
//  used when the cardinality is open-ended (Semester selector in
//  Courses, Folder-Filter in Files). Visual treatment matches the rest
//  of the SubBar vocabulary: 32 pt height, .ultraThinMaterial fill, 0.5
//  pt hairline, primary text – so the user reads them as one family.
//

import SwiftUI

/// Button with a value label and a down-chevron disclosure. Tapping
/// runs `action` – typically presenting a sheet or popover that lets
/// the user pick from many options.
public struct StudAppPickerButton: View {
    private let label: LocalizedStringKey
    private let action: () -> Void

    /// Creates the picker button with a label and a tap action.
    public init(
        _ label: LocalizedStringKey,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.action = action
    }

    /// The label with a down chevron as a button.
    public var body: some View {
        Button(action: self.action) {
            HStack(spacing: 4) {
                Text(self.label)
                    .font(StudAppFont.lato(size: 15, weight: .semibold))
                Image(systemName: "chevron.down")
                    .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, Spacing.s + 2)
            .frame(minHeight: 44) // HIG hit target + Dynamic-Type-safe (no fixed height)
            .studAppMaterialBackground(
                .ultraThin,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(.secondary.opacity(0.2), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
    }
}

#if DEBUG

    #Preview("Light") {
        VStack(spacing: Spacing.l) {
            StudAppPickerButton("SoSe 2026") {}
            StudAppPickerButton("Alle Kurse") {}
        }
        .padding()
    }

    #Preview("Dark") {
        VStack(spacing: Spacing.l) {
            StudAppPickerButton("SoSe 2026") {}
            StudAppPickerButton("Alle Kurse") {}
        }
        .padding()
        .background(StudAppColor.background)
        .preferredColorScheme(.dark)
    }

#endif
