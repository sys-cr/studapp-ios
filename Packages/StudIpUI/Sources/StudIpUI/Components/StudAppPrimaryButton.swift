//
//  StudAppPrimaryButton.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Primary button component (one per screen, the most important action).
//  Part of the central component library.
//

import SwiftUI

/// Size variants for StudAppPrimaryButton.
public enum StudAppButtonSize: Sendable {
    case compact
    case regular
    case large
}

/// Primary button – filled accent background, white text.
/// Uses the accent fill of the active colour scheme.
public struct StudAppPrimaryButton: View {
    private let title: LocalizedStringKey
    private let icon: String?
    private let size: StudAppButtonSize
    private let isLoading: Bool
    private let action: @Sendable () async -> Void

    @Environment(\.isEnabled) private var isEnabled

    /// Creates a primary button with a title, optional icon, size, loading state and async action.
    public init(
        _ title: LocalizedStringKey,
        icon: String? = nil,
        size: StudAppButtonSize = .regular,
        isLoading: Bool = false,
        action: @escaping @Sendable () async -> Void
    ) {
        self.title = title
        self.icon = icon
        self.size = size
        self.isLoading = isLoading
        self.action = action
    }

    /// The filled accent button; runs the action in a task.
    public var body: some View {
        Button {
            Task { await self.action() }
        } label: {
            HStack(spacing: Spacing.s) {
                if self.isLoading {
                    ProgressView()
                        .tint(.white)
                } else if let icon {
                    Image(systemName: icon)
                        .imageScale(.medium)
                }
                Text(self.title)
                    .font(self.fontForSize)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(Color.white)
            .frame(minHeight: HitTarget.minimum)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, self.verticalPadding)
            .background(self.backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: Radius.button))
        }
        .disabled(self.isLoading)
        .accessibilityAddTraits(.isButton)
    }

    private var backgroundColor: Color {
        if !self.isEnabled { return Color.gray.opacity(0.5) }
        return StudAppColor.accent
    }

    private var fontForSize: Font {
        switch self.size {
        case .compact: StudAppFont.callout
        case .regular: StudAppFont.body
        case .large: StudAppFont.headline
        }
    }

    private var verticalPadding: CGFloat {
        switch self.size {
        case .compact: Spacing.s
        case .regular: Spacing.m
        case .large: Spacing.l
        }
    }
}

// MARK: - Previews

#Preview("Regular – Light") {
    StudAppPrimaryButton("Einloggen") {}
        .padding()
        .preferredColorScheme(.light)
}

#Preview("Regular – Dark") {
    StudAppPrimaryButton("Einloggen") {}
        .padding()
        .preferredColorScheme(.dark)
}

#Preview("Large + Icon") {
    StudAppPrimaryButton("Einloggen", icon: "arrow.right", size: .large) {}
        .padding()
}

#Preview("Loading") {
    StudAppPrimaryButton("Einloggen", isLoading: true) {}
        .padding()
}

#Preview("Disabled") {
    StudAppPrimaryButton("Einloggen") {}
        .disabled(true)
        .padding()
}

#Preview("Accessibility XXL") {
    StudAppPrimaryButton("Einloggen") {}
        .padding()
        .environment(\.dynamicTypeSize, .accessibility3)
}
