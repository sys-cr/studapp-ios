//
//  StudAppStepperButton.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Chevron-backward / label / chevron-forward triplet for SubBar slots
//  that step through a value sequence – date in Schedule, page nav in
//  Messages, semester back-stepping in Courses. Visually paired with a
//  `StudAppSegmented` or `StudAppPickerButton` on the left of the
//  SubBar so the row reads as one control.
//

import SwiftUI

/// Stepper-style control with a plain label and two chevron buttons.
///
/// Both chevron callbacks are required parameters – there's no
/// `disabled` state for either side baked in; if the caller wants to
/// disable a direction, it can pass an empty closure and wrap the
/// returned view in `.disabled(true)` to fade the whole control.
public struct StudAppStepperButton: View {
    private let label: String
    private let backwardA11yLabel: LocalizedStringKey
    private let forwardA11yLabel: LocalizedStringKey
    private let onBackward: () -> Void
    private let onForward: () -> Void

    /// Creates the stepper with a label, VoiceOver labels and backward/forward actions.
    public init(
        label: String,
        backwardA11yLabel: LocalizedStringKey,
        forwardA11yLabel: LocalizedStringKey,
        onBackward: @escaping () -> Void,
        onForward: @escaping () -> Void
    ) {
        self.label = label
        self.backwardA11yLabel = backwardA11yLabel
        self.forwardA11yLabel = forwardA11yLabel
        self.onBackward = onBackward
        self.onForward = onForward
    }

    /// Backward chevron, label and forward chevron.
    public var body: some View {
        HStack(spacing: Spacing.xs) {
            Button(action: self.onBackward) {
                Image(systemName: "chevron.backward")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .frame(width: 44, height: 44) // ≥44pt HIG hit target
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(self.backwardA11yLabel)

            Text(verbatim: self.label)
                .font(StudAppFont.lato(size: 15, weight: .medium))
                .lineLimit(1)

            Button(action: self.onForward) {
                Image(systemName: "chevron.forward")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .frame(width: 44, height: 44) // ≥44pt HIG hit target
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(self.forwardA11yLabel)
        }
        .foregroundStyle(.primary)
        .frame(minHeight: 44)
    }
}

#if DEBUG

    #Preview("Light") {
        VStack(spacing: Spacing.l) {
            StudAppStepperButton(
                label: "Di., 19. Mai",
                backwardA11yLabel: "Vorheriger Tag",
                forwardA11yLabel: "Nächster Tag",
                onBackward: {},
                onForward: {}
            )
            StudAppStepperButton(
                label: "KW 20",
                backwardA11yLabel: "Vorherige Woche",
                forwardA11yLabel: "Nächste Woche",
                onBackward: {},
                onForward: {}
            )
        }
        .padding()
    }

    #Preview("Dark") {
        VStack(spacing: Spacing.l) {
            StudAppStepperButton(
                label: "Di., 19. Mai",
                backwardA11yLabel: "Vorheriger Tag",
                forwardA11yLabel: "Nächster Tag",
                onBackward: {},
                onForward: {}
            )
        }
        .padding()
        .background(StudAppColor.background)
        .preferredColorScheme(.dark)
    }

#endif
