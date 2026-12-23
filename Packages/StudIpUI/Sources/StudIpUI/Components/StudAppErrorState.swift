//
//  StudAppErrorState.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Error-state component – icon + understandable error text + retry button.
//  Mandatory state per list view; **never** pass a stack trace through to the UI.
//

import SwiftUI

/// Error state for failed load operations.
///
/// Visually clear as an error (icon + color + text),
/// without PII or stack traces.
public struct StudAppErrorState: View {
    private let title: LocalizedStringResource
    private let message: LocalizedStringResource?
    private let retry: Retry?

    /// Optional retry button shown below the message.
    public struct Retry {
        /// Localized button title.
        public let title: LocalizedStringKey
        /// Async work run when the button is tapped.
        public let perform: @Sendable () async -> Void

        /// Creates a retry action with a title and the work to perform.
        public init(_ title: LocalizedStringKey, perform: @escaping @Sendable () async -> Void) {
            self.title = title
            self.perform = perform
        }
    }

    /// Creates an error state with a title, optional message and optional retry.
    public init(
        title: LocalizedStringResource,
        message: LocalizedStringResource? = nil,
        retry: Retry? = nil
    ) {
        self.title = title
        self.message = message
        self.retry = retry
    }

    /// Warning icon, title, message and optional retry button, centered.
    public var body: some View {
        VStack(spacing: Spacing.l) {
            Image(systemName: "exclamationmark.triangle.fill")
                .studAppSymbolFont(size: 48, weight: .semibold, relativeTo: .largeTitle)
                .foregroundStyle(StudAppColor.dangerOnSurface)
                .accessibilityHidden(true)

            VStack(spacing: Spacing.s) {
                StudAppWordSafeText(source: .localized(self.title), font: StatusTextFont.title)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                if let message {
                    StudAppWordSafeText(source: .localized(message), font: StatusTextFont.message)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }

            if let retry {
                StudAppPrimaryButton(retry.title, icon: "arrow.clockwise", size: .compact) {
                    await retry.perform()
                }
                .padding(.top, Spacing.s)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.xxl)
        // Fill the available height (matches StudAppLoadingIndicator /
        // StudAppEmptyState) so transitions between status states do
        // not collapse the layout to its intrinsic content size; scroll
        // where the texts need more than that.
        .scrollsWhenTall()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Previews

#Preview("With Retry") {
    StudAppErrorState(
        title: "Hochschulliste konnte nicht geladen werden",
        message: "Bitte prüfe deine Internetverbindung.",
        retry: .init("Erneut versuchen") { /* no-op */ }
    )
    .padding()
}

#Preview("Title Only") {
    StudAppErrorState(
        title: "Etwas ist schiefgelaufen"
    )
    .padding()
}

#Preview("Dark") {
    StudAppErrorState(
        title: "Hochschulliste konnte nicht geladen werden",
        message: "Bitte prüfe deine Internetverbindung.",
        retry: .init("Erneut versuchen") { /* no-op */ }
    )
    .padding()
    .preferredColorScheme(.dark)
}

#Preview("Accessibility XXL") {
    StudAppErrorState(
        title: "Hochschulliste konnte nicht geladen werden",
        message: "Bitte prüfe deine Internetverbindung.",
        retry: .init("Erneut versuchen") { /* no-op */ }
    )
    .padding()
    .environment(\.dynamicTypeSize, .accessibility3)
}
