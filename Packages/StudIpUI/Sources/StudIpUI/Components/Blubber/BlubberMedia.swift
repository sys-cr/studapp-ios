//
// BlubberMedia.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Display-only pieces for chat pictures. Loading happens elsewhere; these
// views show a fixed-size placeholder until a bitmap arrives, so rows
// never jump while scrolling.
//

import CoreGraphics
import SwiftUI

/// Author avatar: initials circle, replaced by the picture once loaded.
public struct BlubberAvatar: View {
    /// Diameter in points.
    public static let size: CGFloat = 28

    private let initials: String
    private let image: CGImage?

    /// Creates the avatar; `image` is the decoded picture, if any.
    public init(name: String?, image: CGImage?) {
        self.initials = Self.initials(of: name)
        self.image = image
    }

    /// The rendered view.
    public var body: some View {
        ZStack {
            Circle().fill(StudAppColor.accentSoft)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(self.initials)
                    .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption)
                    .foregroundStyle(StudAppColor.accent)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    static func initials(of name: String?) -> String {
        let parts = (name ?? "").split(whereSeparator: \.isWhitespace).filter { $0.first?.isLetter == true }
        let letters = [parts.first, parts.count > 1 ? parts.last : nil].compactMap { $0?.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

/// State of an inline picture tile.
public enum BlubberImageTileState {
    /// Allowed, not loaded yet (or failed): placeholder with a picture glyph.
    case placeholder
    /// Loaded bitmap.
    case loaded(CGImage)
    /// Not fetched on purpose (foreign host); opens only on tap.
    case external
}

/// Inline picture of a message: fixed 4:3 frame, opens on tap.
public struct BlubberImageTile: View {
    /// Width of a tile in points.
    public static let width: CGFloat = 220

    private let state: BlubberImageTileState
    private let label: LocalizedStringKey
    private let externalTitle: LocalizedStringKey
    private let hint: LocalizedStringKey
    private let action: () -> Void

    /// Creates the tile; `label` names the picture for VoiceOver.
    public init(
        state: BlubberImageTileState,
        label: LocalizedStringKey,
        externalTitle: LocalizedStringKey,
        hint: LocalizedStringKey,
        action: @escaping () -> Void
    ) {
        self.state = state
        self.label = label
        self.externalTitle = externalTitle
        self.hint = hint
        self.action = action
    }

    /// The rendered view.
    public var body: some View {
        Button(action: self.action) {
            self.content
                .frame(width: Self.width, height: Self.width * 3 / 4)
                .background(StudAppColor.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: Radius.button))
                .overlay(RoundedRectangle(cornerRadius: Radius.button).stroke(Color.primary.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(self.label)
        .accessibilityHint(self.hint)
    }

    @ViewBuilder private var content: some View {
        switch self.state {
        case let .loaded(image):
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
        case .placeholder:
            Image(systemName: "photo")
                .font(.title2)
                .foregroundStyle(StudAppColor.textSecondary)
        case .external:
            VStack(spacing: Spacing.xs) {
                Image(systemName: "photo.badge.arrow.down").font(.title2)
                Text(self.externalTitle)
                    .font(StudAppFont.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(StudAppColor.textSecondary)
            .padding(Spacing.s)
        }
    }
}
