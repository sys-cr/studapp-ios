//
//  StudAppSearchField.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Inline search input for SubBar slots and list headers. Mirrors the
//  `UISearchBar.minimal` style but uses the same material recipe as
//  `StudAppPickerButton` / `StudAppStepperButton` (.ultraThinMaterial,
//  hairline, 32 pt height) so the SubBar vocabulary stays coherent
//  across Announcements / Courses / Files.
//

import SwiftUI

/// Search field with a magnifier icon, placeholder, and an opt-out
/// clear button that appears only while the user has typed something.
///
/// The text binding is owned by the caller, so the field works equally
/// well inline (in a SubBar) and as the data source for a search-filter
/// `Task` that lives on the view model.
public struct StudAppSearchField: View {
    @Binding private var text: String
    private let placeholder: LocalizedStringKey
    private let clearA11yLabel: LocalizedStringKey

    /// Creates a search field bound to `text` with a placeholder and a clear-button VoiceOver label.
    public init(
        text: Binding<String>,
        placeholder: LocalizedStringKey,
        clearA11yLabel: LocalizedStringKey
    ) {
        self._text = text
        self.placeholder = placeholder
        self.clearA11yLabel = clearA11yLabel
    }

    /// Magnifying glass, text field and clear button.
    public var body: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: "magnifyingglass")
                .studAppSymbolFont(size: 14, weight: .medium, relativeTo: .subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)

            self.textField

            if !self.text.isEmpty {
                Button {
                    self.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .studAppSymbolFont(size: 14, relativeTo: .subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(self.clearA11yLabel)
            }
        }
        .padding(.horizontal, Spacing.s + 2)
        .frame(minHeight: 44) // HIG hit target + Dynamic-Type-safe
        .frame(maxWidth: .infinity)
        .studAppMaterialBackground(
            .ultraThin,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.secondary.opacity(0.2), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var textField: some View {
        // `textInputAutocapitalization` is iOS-only; the package also
        // builds on macOS for SwiftUI-preview hosting, so the iOS-only
        // modifiers live behind an `#if os(iOS)` branch.
        #if os(iOS)
            TextField(self.placeholder, text: self.$text)
                .font(StudAppFont.lato(size: 15))
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        #else
            TextField(self.placeholder, text: self.$text)
                .font(StudAppFont.lato(size: 15))
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
        #endif
    }
}

#if DEBUG

    private struct StudAppSearchFieldPreviewHost: View {
        @State private var query: String = ""

        var body: some View {
            VStack(spacing: Spacing.l) {
                StudAppSearchField(
                    text: self.$query,
                    placeholder: "In Ankündigungen suchen",
                    clearA11yLabel: "Suche zurücksetzen"
                )
                Text(verbatim: "Aktuelle Suche: \(self.query.isEmpty ? "–" : self.query)")
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .padding()
        }
    }

    #Preview("Light") {
        StudAppSearchFieldPreviewHost()
    }

    #Preview("Dark") {
        StudAppSearchFieldPreviewHost()
            .background(StudAppColor.background)
            .preferredColorScheme(.dark)
    }

#endif
