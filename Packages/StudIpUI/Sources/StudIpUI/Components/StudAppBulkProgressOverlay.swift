//
//  StudAppBulkProgressOverlay.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Modal-style overlay shown while a bulk action is in flight against
//  the Stud.IP server (e.g. bulk mark-as-read patches a batch of
//  messages with concurrency-limit 4). Threshold for showing is a
//  caller decision; the convention is to show it only for ≥ 10 items
//  so a 3-tap edit doesn't flash a modal.
//
//  Reuse: every list view with a bulk action that hits the network
//  must use this overlay, never an inline `ProgressView`. The visual
//  treatment (regular material + sheet radius + soft shadow) matches
//  the system "share is happening" sheet style.
//

import SwiftUI

/// Modal-style linear-progress overlay for bulk actions.
public struct StudAppBulkProgressOverlay: View {
    private let title: LocalizedStringKey
    private let progress: Double

    /// Creates the overlay; `progress` is clamped to 0...1.
    public init(title: LocalizedStringKey, progress: Double) {
        self.title = title
        self.progress = max(0, min(1, progress))
    }

    /// Dimmed backdrop with the title and a linear progress bar.
    public var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
            VStack(spacing: Spacing.m) {
                ProgressView(value: self.progress)
                    .progressViewStyle(.linear)
                    .tint(StudAppColor.brand)
                    .frame(width: 240)
                Text(self.title)
                    .font(StudAppFont.lato(size: 13))
                    .foregroundStyle(StudAppColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(Spacing.xl)
            .studAppMaterialBackground(
                .regular,
                in: RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous)
                    .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 4)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(self.title))
        .accessibilityValue(Text(String(format: "%d%%", Int(self.progress * 100))))
    }
}

// MARK: - Previews

#Preview("35% – mid run") {
    ZStack {
        StudAppColor.background
        StudAppBulkProgressOverlay(title: "Markiere 13 von 37 …", progress: 0.35)
    }
}

#Preview("Dark") {
    ZStack {
        StudAppColor.background
        StudAppBulkProgressOverlay(title: "Markiere 23 von 50 …", progress: 0.46)
    }
    .preferredColorScheme(.dark)
}
