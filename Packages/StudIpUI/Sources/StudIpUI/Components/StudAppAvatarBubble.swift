//
//  StudAppAvatarBubble.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Avatar bubble for `StudAppUnifiedNavBar`: the Stud.IP profile picture
//  when one is loaded, otherwise white initials on the accent colour; 44 pt
//  hit target for HIG compliance.
//

import SwiftUI

/// Compact user avatar for the unified nav bar. Tap typically opens
/// Settings.
public struct StudAppAvatarBubble: View {
    private let initials: String
    private let image: Image?
    private let a11yLabel: LocalizedStringKey
    private let action: () -> Void

    /// Creates the bubble.
    ///
    /// - Parameters:
    ///   - initials: Shown while no picture is loaded.
    ///   - image: The profile picture, when available.
    ///   - a11yLabel: VoiceOver label.
    ///   - action: Tap action.
    public init(
        initials: String,
        image: Image? = nil,
        a11yLabel: LocalizedStringKey,
        action: @escaping () -> Void
    ) {
        let trimmed = String(initials.prefix(2)).uppercased()
        self.initials = trimmed.isEmpty ? "?" : trimmed
        self.image = image
        self.a11yLabel = a11yLabel
        self.action = action
    }

    /// Circle diameter; grows with the type size so the initials keep
    /// their room instead of being clipped by a fixed circle, and is
    /// capped so the bubble never outgrows the bar it sits in.
    @ScaledMetric(relativeTo: .caption2) private var diameter: CGFloat = 28

    /// The tappable initials circle.
    public var body: some View {
        let size = min(self.diameter, 38)
        return Button(action: self.action) {
            Group {
                if let image {
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                } else {
                    Text(verbatim: self.initials)
                        .font(StudAppFont.lato(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        // The circle stops growing at the bar's height; the
                        // two letters shrink to stay whole inside it.
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .padding(4)
                        .frame(width: size, height: size)
                        // White is readable on the accent in every scheme,
                        // on the light end of the gradient in none.
                        .background(StudAppColor.accent, in: Circle())
                }
            }
            .contentShape(Circle())
            .frame(width: max(HitTarget.minimum, size), height: max(HitTarget.minimum, size))
        }
        .accessibilityLabel(Text(self.a11yLabel))
    }
}

#if DEBUG

    #Preview("Light") {
        HStack(spacing: Spacing.l) {
            StudAppAvatarBubble(initials: "DS", a11yLabel: "Profil") {}
            StudAppAvatarBubble(initials: "M", a11yLabel: "Profil") {}
            StudAppAvatarBubble(initials: "", a11yLabel: "Profil") {}
        }
        .padding()
    }

    #Preview("Dark") {
        HStack(spacing: Spacing.l) {
            StudAppAvatarBubble(initials: "DS", a11yLabel: "Profil") {}
        }
        .padding()
        .background(StudAppColor.background)
        .preferredColorScheme(.dark)
    }

#endif
