//
// BlubberComposer.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Bottom composer of a channel: a growing text field and a send button
// with a label, never an icon alone.
//

import SwiftUI

/// Message input with send button.
public struct BlubberComposer: View {
    @Binding private var text: String
    private let placeholder: LocalizedStringKey
    private let sendTitle: LocalizedStringKey
    private let isEnabled: Bool
    private let onSend: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates the composer; `isEnabled` gates the send button beyond "text is empty".
    public init(
        text: Binding<String>,
        placeholder: LocalizedStringKey,
        sendTitle: LocalizedStringKey,
        isEnabled: Bool = true,
        onSend: @escaping () -> Void
    ) {
        self._text = text
        self.placeholder = placeholder
        self.sendTitle = sendTitle
        self.isEnabled = isEnabled
        self.onSend = onSend
    }

    private var canSend: Bool {
        self.isEnabled && self.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    /// The rendered view.
    public var body: some View {
        // Accessibility sizes stack the field above a full-width button so
        // neither the text nor the label gets truncated.
        let layout = self.dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: Spacing.s))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: Spacing.s))
        layout {
            TextField(self.placeholder, text: self.$text, axis: .vertical)
                .lineLimit(1 ... 6)
                .font(StudAppFont.body)
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s)
                .frame(maxWidth: .infinity)
                .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))
                .accessibilityIdentifier("blubber.composer.input")
            // Drawn by hand rather than with a system style: a disabled
            // system button is dimmed by the framework until its lettering
            // misses the contrast minimum. Here the inactive state keeps
            // full-strength secondary text on the plain surface and reads
            // as inactive through colour and weight instead.
            Button(action: self.onSend) {
                Label(self.sendTitle, systemImage: "paperplane.fill")
                    .labelStyle(.titleAndIcon)
                    .font(StudAppFont.footnote.weight(.semibold))
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, Spacing.m)
                    .frame(minHeight: HitTarget.minimum)
                    .foregroundStyle(self.canSend ? Color.white : StudAppColor.textSecondary)
                    .background(
                        self.canSend ? StudAppColor.accent : StudAppColor.backgroundSecondary,
                        in: RoundedRectangle(cornerRadius: Radius.button)
                    )
            }
            .buttonStyle(BlubberSendButtonStyle())
            .disabled(self.canSend == false)
            .accessibilityIdentifier("blubber.composer.send")
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .studAppMaterialBackground(.ultraThin)
    }
}

/// Button style that renders the label as handed in. The stock styles fade
/// a disabled button until its lettering misses the contrast minimum; the
/// composer says "inactive" through colour and surface instead.
private struct BlubberSendButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
