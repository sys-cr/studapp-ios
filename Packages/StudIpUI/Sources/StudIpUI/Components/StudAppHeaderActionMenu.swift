//
//  StudAppHeaderActionMenu.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Trailing-slot action-menu bubble of the unified nav-bar. Replaces
//  the previous avatar bubble – every tab-root carries this menu, the
//  menu content is supplied by the caller via the `content` view-builder.
//
//  Visual spec:
//   - 34 pt circle, hit-target 44x44 pt.
//   - Light mode: regular-material fill + primary stroke (2 pt) +
//     primary-tinted glyph.
//   - Dark mode: white(0.9) fill, no stroke, black glyph (the fill
//     carries the contrast alone).
//   - Inner glyph: `StudAppIcon(.action)` (Stud.IP three-dots), 17x17 pt.
//   - SwiftUI `Menu`-wrapper – no custom sheet, iOS standard popover.
//
//  Used by every tab-root via the `StudAppMainToolbarConfig.trailingMenu`
//  slot. Push-detail variants of the bar can also consume the same
//  component when they want a contextual menu in the trailing slot.
//

import SwiftUI

/// Trailing-slot action-menu component for the unified nav-bar. Pure
/// presentation – caller supplies the menu items as a SwiftUI
/// `@ViewBuilder` content closure.
public struct StudAppHeaderActionMenu<Content: View>: View {
    private let a11yLabel: LocalizedStringKey
    private let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme

    /// - Parameters:
    ///   - a11yLabel: VoiceOver label for the menu trigger.
    ///       Defaults to `"navbar.action_menu.a11y_label"` – the
    ///       generic key. Pass a more specific key when the menu has a
    ///       distinct purpose (e.g. edit-mode "Done"-button replacement
    ///       is **not** this component; this is for the resting state).
    ///   - content: `Menu`-content. Caller can use `Button`,
    ///       `Divider`, `Section`, `Menu` (nested) – standard SwiftUI
    ///       menu API.
    public init(
        a11yLabel: LocalizedStringKey = "navbar.action_menu.a11y_label",
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.a11yLabel = a11yLabel
        self.content = content
    }

    /// A menu with the given content behind the header trigger button.
    public var body: some View {
        Menu {
            self.content()
        } label: {
            ZStack {
                self.bubbleBackground
                StudAppIcon(.action)
                    .frame(width: 17, height: 17)
                    .foregroundStyle(self.glyphColor)
                    .accessibilityHidden(true)
            }
            .frame(width: 44, height: 44) // hit-target (HIG)
            .contentShape(Circle())
        }
        .accessibilityLabel(Text(self.a11yLabel))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(StudAppHeaderActionMenuID.identifier)
    }

    // MARK: - Bubble chrome

    private var bubbleBackground: some View {
        // Solid brand-colored fill in light mode (Campus Indigo /
        // institution accent), solid white in dark mode so the bubble
        // stays high-contrast against dark surfaces without burning
        // the accent down to an unreadable shade. Glyph color
        // inverts accordingly. Identical 34 pt diameter for both
        // modes; no stroke.
        Circle()
            .fill(self.colorScheme == .dark
                ? Color.white.opacity(0.9)
                : StudAppColor.accent)
            .frame(width: 34, height: 34)
    }

    private var glyphColor: Color {
        // White glyph on the accent fill: every colour scheme keeps its
        // fill at ≥ 4.5:1 against white, so the pair clears AA.
        self.colorScheme == .dark ? .black : .white
    }
}

// MARK: - Previews

#Preview("Header Action Menu – Light") {
    HStack {
        Spacer()
        StudAppHeaderActionMenu {
            Button("Auswählen") {}
            Divider()
            Button("Einstellungen") {}
        }
    }
    .padding()
    .preferredColorScheme(.light)
}

#Preview("Header Action Menu – Dark") {
    HStack {
        Spacer()
        StudAppHeaderActionMenu {
            Button("Auswählen") {}
            Divider()
            Button("Einstellungen") {}
        }
    }
    .padding()
    .background(Color.black)
    .preferredColorScheme(.dark)
}

/// Stable XCUITest hook for `StudAppHeaderActionMenu`. Lives on a
/// non-generic namespace because Swift forbids static stored
/// properties on generic types.
public enum StudAppHeaderActionMenuID {
    /// Accessibility identifier of the header action menu trigger.
    public static let identifier = "navbar.action_menu"
}
