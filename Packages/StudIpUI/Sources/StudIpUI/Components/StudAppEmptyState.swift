//
//  StudAppEmptyState.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Empty-state component – icon + title + optional description + optional CTA.
//  Mandatory state per list view.
//

import SwiftUI

/// Empty state for lists, searches, and content without data.
///
/// Convention: icon **plus** text, status never via color alone.
public struct StudAppEmptyState: View {
    private let systemImage: String
    private let title: LocalizedStringResource
    private let description: LocalizedStringResource?
    private let primaryAction: Action?
    private let secondaryAction: Action?

    /// Optional call to action shown below the text.
    public struct Action {
        /// Localized button title.
        public let title: LocalizedStringKey
        /// Async work run when the button is tapped.
        public let perform: @Sendable () async -> Void

        /// Creates an action with a title and the work to perform.
        public init(_ title: LocalizedStringKey, perform: @escaping @Sendable () async -> Void) {
            self.title = title
            self.perform = perform
        }
    }

    /// Creates an empty state with an SF Symbol, title, optional description
    /// and up to two actions; the second one is drawn as a plain text button.
    public init(
        systemImage: String,
        title: LocalizedStringResource,
        description: LocalizedStringResource? = nil,
        primaryAction: Action? = nil,
        secondaryAction: Action? = nil
    ) {
        self.systemImage = systemImage
        self.title = title
        self.description = description
        self.primaryAction = primaryAction
        self.secondaryAction = secondaryAction
    }

    /// Icon, title, description and optional action button, centered.
    public var body: some View {
        VStack(spacing: Spacing.l) {
            // Brand-tinted icon pill – `accentSoft` background with
            // `brand` tint on the icon. Gives every empty state a
            // subtle colour note, while keeping the icon-plus-text
            // principle (state never only via colour – title + an
            // optional description are still there).
            Image(systemName: self.systemImage)
                .studAppSymbolFont(size: 36, weight: .regular, relativeTo: .largeTitle)
                .foregroundStyle(StudAppColor.accentOnSoft)
                .frame(width: 88, height: 88)
                .background(StudAppColor.accentSoft, in: Circle())
                .accessibilityHidden(true)

            VStack(spacing: Spacing.s) {
                StudAppWordSafeText(source: .localized(self.title), font: StatusTextFont.title)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                if let description {
                    StudAppWordSafeText(source: .localized(description), font: StatusTextFont.message)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }

            if let primaryAction {
                StudAppPrimaryButton(primaryAction.title, size: .compact) {
                    await primaryAction.perform()
                }
                .padding(.top, Spacing.s)
            }
            if let secondaryAction {
                Button {
                    Task { await secondaryAction.perform() }
                } label: {
                    Text(secondaryAction.title)
                        .font(StudAppFont.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(StudAppColor.accentOnSoft)
                        .frame(minHeight: HitTarget.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.xxl)
        // Fill the available height so the empty state stays vertically
        // centered in the container instead of collapsing to its
        // intrinsic size – matches StudAppLoadingIndicator so the
        // transition loading → empty does not shrink the layout. Where
        // the texts need more height than that, it scrolls.
        .scrollsWhenTall()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#Preview("With Description") {
    StudAppEmptyState(
        systemImage: "building.columns",
        title: "Keine Hochschulen gefunden",
        description: "Versuche es mit einem anderen Suchbegriff oder Kürzel."
    )
    .padding()
}

#Preview("With CTA") {
    StudAppEmptyState(
        systemImage: "wifi.slash",
        title: "Keine Verbindung",
        description: "Wir konnten die Hochschulliste nicht laden.",
        primaryAction: .init("Erneut versuchen") { /* no-op */ }
    )
    .padding()
}

#Preview("Title Only") {
    StudAppEmptyState(
        systemImage: "magnifyingglass",
        title: "Keine Treffer"
    )
    .padding()
}

#Preview("Dark") {
    StudAppEmptyState(
        systemImage: "building.columns",
        title: "Keine Hochschulen gefunden",
        description: "Versuche es mit einem anderen Suchbegriff."
    )
    .padding()
    .preferredColorScheme(.dark)
}

#Preview("Accessibility XXL") {
    StudAppEmptyState(
        systemImage: "building.columns",
        title: "Keine Hochschulen gefunden",
        description: "Versuche es mit einem anderen Suchbegriff."
    )
    .padding()
    .environment(\.dynamicTypeSize, .accessibility3)
}
