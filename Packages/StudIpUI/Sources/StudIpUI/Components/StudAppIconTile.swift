//
//  StudAppIconTile.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Rounded-square icon tile with a brand-tinted background. Wraps
//  either a Stud.IP custom icon (`StudAppSymbol`) or a SF Symbol in
//  the same brand-soft surface that the CourseDetail widget headers
//  already use (`StudAppColor.accentSoft` + brand glyph). Pulls the
//  recurring pattern out of the call sites so the same visual
//  treatment can be applied to every brand-tinted icon spot – it
//  keeps lila glyphs readable on the dark-mode surface.
//
//  Two style variants:
//    * `.soft` (default) – `accentSoft` filled rounded square,
//      brand-tinted glyph. Works in light + dark mode (the
//      `accentSoft` token already adapts), gives the icon enough
//      contrast against the card chrome behind it.
//    * `.compact` – same chrome but smaller frame (24 pt). For
//      inline row contexts (e.g. lecturer contact-row affordances)
//      where a 32 pt tile would dwarf the row text.
//
//  Both variants render the asset as a template, so the caller
//  doesn't override the colour – the tile uses the active colour
//  scheme's accent like the rest of the app.
//

import SwiftUI

/// Visual size variant for `StudAppIconTile`.
public enum StudAppIconTileSize: Sendable {
    /// 32 x 32 tile, 18-pt glyph. Used in widget headers.
    case standard
    /// 24 x 24 tile, 14-pt glyph. Used in inline rows.
    case compact

    var tile: CGFloat {
        switch self {
        case .standard: 32
        case .compact: 24
        }
    }

    var glyph: CGFloat {
        switch self {
        case .standard: 18
        case .compact: 14
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .standard: 8
        case .compact: 6
        }
    }
}

/// Icon source – either a Stud.IP custom asset or an SF symbol.
public enum StudAppIconTileSource: Sendable {
    case studApp(StudAppSymbol)
    case systemImage(String)
}

/// Brand-tinted rounded-square tile around an icon. Use everywhere
/// a lila glyph would otherwise sit directly on a card surface –
/// the tile guarantees enough contrast in both light and dark mode
/// (`accentSoft` adapts per scheme), gets a consistent visual
/// rhythm across all widget headers and inline action icons.
public struct StudAppIconTile: View {
    private let source: StudAppIconTileSource
    private let size: StudAppIconTileSize

    /// Creates a tile around the icon source in the given size.
    public init(
        _ source: StudAppIconTileSource,
        size: StudAppIconTileSize = .standard
    ) {
        self.source = source
        self.size = size
    }

    /// The accent-tinted glyph on a soft rounded-square tile.
    public var body: some View {
        self.glyph
            .frame(width: self.size.glyph, height: self.size.glyph)
            .foregroundStyle(self.glyphColor)
            .frame(width: self.size.tile, height: self.size.tile)
            .background(
                StudAppColor.accentSoft,
                in: RoundedRectangle(cornerRadius: self.size.cornerRadius, style: .continuous)
            )
            .accessibilityHidden(true)
    }

    /// The scheme's text accent, readable on its soft tint (≥ 4.5:1).
    private var glyphColor: Color {
        StudAppColor.accentOnSoft
    }

    @ViewBuilder
    private var glyph: some View {
        switch self.source {
        case let .studApp(symbol):
            StudAppIcon(symbol)
        case let .systemImage(name):
            Image(systemName: name)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .fontWeight(.semibold)
        }
    }
}

#if DEBUG

    #Preview("Tile – light") {
        VStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.l) {
                StudAppIconTile(.studApp(.wiki))
                StudAppIconTile(.studApp(.courseware))
                StudAppIconTile(.studApp(.forum))
                StudAppIconTile(.studApp(.evaluation))
            }
            HStack(spacing: Spacing.l) {
                StudAppIconTile(.systemImage("envelope"), size: .compact)
                StudAppIconTile(.systemImage("envelope.badge"), size: .compact)
                StudAppIconTile(.studApp(.persons2), size: .compact)
                StudAppIconTile(.studApp(.notification), size: .compact)
            }
        }
        .padding()
    }

    #Preview("Tile – dark") {
        VStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.l) {
                StudAppIconTile(.studApp(.wiki))
                StudAppIconTile(.studApp(.courseware))
                StudAppIconTile(.studApp(.forum))
                StudAppIconTile(.studApp(.evaluation))
            }
            HStack(spacing: Spacing.l) {
                StudAppIconTile(.systemImage("envelope"), size: .compact)
                StudAppIconTile(.systemImage("envelope.badge"), size: .compact)
                StudAppIconTile(.studApp(.persons2), size: .compact)
                StudAppIconTile(.studApp(.notification), size: .compact)
            }
        }
        .padding()
        .background(StudAppColor.background)
        .preferredColorScheme(.dark)
    }

#endif
