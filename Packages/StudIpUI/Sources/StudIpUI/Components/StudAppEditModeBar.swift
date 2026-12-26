//
//  StudAppEditModeBar.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Bottom action bar for multi-select edit modes in any list view.
//  A 56 pt strip with the aurora wash + `.ultraThinMaterial` + 0.5 pt
//  hairline-top, so it reads as part of the app's chrome.
//
//  Slot semantics (locked, do not invent new positions per feature):
//    - **leading**: secondary scope action – "Mark all unread",
//      "Select all", etc. Renders as an icon + label,
//      same weight as the StudAppPickerButton text.
//    - **trailing**: primary commit action – "Mark (N)",
//      "Delete (N)" etc. Renders as a `StudAppPrimaryButton`-styled
//      capsule pill. Disabled when nothing is selected.
//    - **Done** lives in the header (back-button slot of
//      `studAppUnifiedNavBar` / native NavBar via `.navigationBarItems`)
//      – *not* duplicated here.
//
//  Reuse: every list view that wires multi-select (Announcements,
//  Messages, Files-Multi-Select, …) must use this bar verbatim.
//  No per-feature variant – that's the entire point of a shared component.
//

import SwiftUI

/// Bottom action bar shown while a list is in multi-select edit mode.
public struct StudAppEditModeBar: View {
    private let leadingTitle: LocalizedStringKey
    private let leadingIcon: String
    private let leadingEnabled: Bool
    private let leadingAction: @MainActor @Sendable () -> Void
    private let primaryTitle: LocalizedStringKey
    private let primaryEnabled: Bool
    private let primaryAction: @MainActor @Sendable () -> Void

    @Environment(\.studAppPrefersOpaqueSurfaces) private var reduceTransparency

    /// Creates the bar with a leading secondary action and a primary action.
    public init(
        leadingTitle: LocalizedStringKey,
        leadingIcon: String,
        leadingEnabled: Bool,
        leadingAction: @escaping @MainActor @Sendable () -> Void,
        primaryTitle: LocalizedStringKey,
        primaryEnabled: Bool,
        primaryAction: @escaping @MainActor @Sendable () -> Void
    ) {
        self.leadingTitle = leadingTitle
        self.leadingIcon = leadingIcon
        self.leadingEnabled = leadingEnabled
        self.leadingAction = leadingAction
        self.primaryTitle = primaryTitle
        self.primaryEnabled = primaryEnabled
        self.primaryAction = primaryAction
    }

    /// The bar with its two actions on a translucent or opaque background.
    public var body: some View {
        self.actions
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.xs)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background { self.surface }
            .overlay(alignment: .top) {
                Rectangle()
                    .frame(height: 0.5)
                    .foregroundStyle(.secondary.opacity(0.25))
            }
    }

    /// Side by side; below each other where the texts are too wide for that.
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                self.leadingButton
                Spacer(minLength: Spacing.m)
                self.primaryPill
            }
            VStack(spacing: 0) {
                self.primaryPill
                self.leadingButton
            }
        }
    }

    @ViewBuilder private var surface: some View {
        // Aurora wash, so the edit bar reads as part of the app's
        // chrome. Suppressed under Reduce Transparency in
        // favor of an opaque base.
        if !self.reduceTransparency {
            StudAppGradient.band
                .opacity(StudAppAuroraWash.editBar)
                .blur(radius: 10)
                .allowsHitTesting(false)
        }
        Rectangle()
            .fill(self.reduceTransparency
                ? AnyShapeStyle(StudAppColor.backgroundSecondary)
                : AnyShapeStyle(.ultraThinMaterial))
            .allowsHitTesting(false)
    }

    private var leadingButton: some View {
        Button {
            self.leadingAction()
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: self.leadingIcon)
                    .studAppSymbolFont(size: 15, weight: .semibold, relativeTo: .subheadline)
                Text(self.leadingTitle)
                    .font(StudAppFont.lato(size: 15, weight: .semibold))
            }
            .foregroundStyle(self.leadingEnabled ? Color.primary : Color.secondary)
            .frame(minHeight: HitTarget.minimum)
            .contentShape(Rectangle())
        }
        .disabled(self.leadingEnabled == false)
        .accessibilityAddTraits(.isButton)
    }

    private var primaryPill: some View {
        Button {
            self.primaryAction()
        } label: {
            Text(self.primaryTitle)
                .font(StudAppFont.lato(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s)
                .background(
                    Capsule().fill(self.primaryEnabled
                        ? AnyShapeStyle(self.activeAccent)
                        : AnyShapeStyle(Color.secondary.opacity(0.4)))
                )
                .frame(minHeight: HitTarget.minimum)
                .contentShape(Rectangle())
        }
        .disabled(self.primaryEnabled == false)
        .accessibilityAddTraits(.isButton)
    }

    private var activeAccent: Color {
        StudAppColor.accent
    }
}

// MARK: - Previews

#Preview("Disabled + empty selection") {
    VStack {
        Spacer()
        StudAppEditModeBar(
            leadingTitle: "Alle ungelesenen",
            leadingIcon: "envelope.badge",
            leadingEnabled: false,
            leadingAction: {},
            primaryTitle: "Markieren (0)",
            primaryEnabled: false,
            primaryAction: {}
        )
    }
}

#Preview("Active") {
    VStack {
        Spacer()
        StudAppEditModeBar(
            leadingTitle: "Alle ungelesenen",
            leadingIcon: "envelope.badge",
            leadingEnabled: true,
            leadingAction: {},
            primaryTitle: "Markieren (3)",
            primaryEnabled: true,
            primaryAction: {}
        )
    }
}

#Preview("Dark") {
    VStack {
        Spacer()
        StudAppEditModeBar(
            leadingTitle: "Alle ungelesenen",
            leadingIcon: "envelope.badge",
            leadingEnabled: true,
            leadingAction: {},
            primaryTitle: "Markieren (17)",
            primaryEnabled: true,
            primaryAction: {}
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Dynamic Type XXL") {
    VStack {
        Spacer()
        StudAppEditModeBar(
            leadingTitle: "Alle ungelesenen",
            leadingIcon: "envelope.badge",
            leadingEnabled: true,
            leadingAction: {},
            primaryTitle: "Markieren (3)",
            primaryEnabled: true,
            primaryAction: {}
        )
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}
