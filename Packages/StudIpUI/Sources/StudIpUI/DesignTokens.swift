//
//  DesignTokens.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Central design tokens of the app.
//  Single source of truth for spacings, radii, shadows, and colors.
//  Feature modules must not hard-code values.
//

import SwiftUI

// MARK: - Spacings (4-point grid)

/// Unified spacing system on a 4-pt grid.
public enum Spacing {
    /// 2 pt – very tight gaps inside a control.
    public static let xxs: CGFloat = 2
    /// 4 pt – internal padding.
    public static let xs: CGFloat = 4
    /// 8 pt – default gap between related elements.
    public static let s: CGFloat = 8
    /// 12 pt
    public static let m: CGFloat = 12
    /// 16 pt – main iPhone padding.
    public static let l: CGFloat = 16
    /// 24 pt – section gaps.
    public static let xl: CGFloat = 24
    /// 32 pt – large separations.
    public static let xxl: CGFloat = 32
    /// 48 pt – screen level.
    public static let xxxl: CGFloat = 48
}

// MARK: - Corner Radii

/// Corner radii of the design system, as a namespace of constants.
///
/// Views take their radius from here rather than from a literal, so the
/// rounding stays consistent across components.
public enum Radius {
    /// 10 pt – standard buttons.
    public static let button: CGFloat = 10
    /// 14 pt – cards / containers.
    public static let card: CGFloat = 14
    /// 18 pt – large cards / sheets.
    public static let sheet: CGFloat = 18
}

// MARK: - Brand, semantic, and course colors

/// Colors live in the asset catalog (`Resources/Assets.xcassets`)
/// so light / dark / high-contrast variants apply automatically; the hex
/// values live in the color sets there.
public enum StudAppColor {
    // MARK: Brand

    /// Accent fill of the active colour scheme – buttons, selection,
    /// filled badges; carries white text. Aurora: light `#5D3DC0`,
    /// dark `#7D5EE8`.
    ///
    /// `brand` is an alias. Both follow
    /// ``StudAppActiveColorScheme``.
    public static var accent: Color {
        StudAppActiveColorScheme.color(.fill)
    }

    /// Accent fill of the active colour scheme – identical to `accent`.
    public static var brand: Color {
        StudAppActiveColorScheme.color(.fill)
    }

    /// Deeper brand shade for pressed states, depth layering, or
    /// elevated brand surfaces over the accent. Light `#4928A3`,
    /// dark `#9F84FF` (the dark-mode value is intentionally
    /// **lighter** than `accent` – pressed states should still feel
    /// elevated against a dark base).
    public static var accentStrong: Color {
        StudAppActiveColorScheme.color(.strong)
    }

    /// The bundle the colour assets live in.
    ///
    /// Exposed so the contrast test can resolve the same assets the views do,
    /// rather than re-declaring the values and then checking its own copy.
    static let assetBundle = Bundle.module

    /// Pale brand-tinted surface – for highlight pills, hover/focus
    /// halos, and "selected" backgrounds where a full-saturation
    /// `accent` would be too loud. Light `#EFEBFB`, dark `#1E1735`.
    public static var accentSoft: Color {
        StudAppActiveColorScheme.color(.soft)
    }

    /// Glyph on an `accentSoft` tile (icon tiles, widget headers, empty
    /// states). Light `#5D3DC0`, dark `#9F84FF` – the brand shade is too
    /// dark on the dark tile. Increased contrast: `#4928A3` / `#C6B8FA`.
    public static var accentOnSoft: Color {
        StudAppActiveColorScheme.color(.text)
    }

    // MARK: Backgrounds

    /// Main background. Light: `#FFFFFF`. Dark: Stud.IP anthracite
    /// `#0F1217` – deliberately not pure iOS black, so the app does
    /// not feel "cold" and matches the Stud.IP web experience.
    public static var background: Color {
        Color("Background", bundle: .module)
    }

    /// Secondary background – e.g. card background, search bar track.
    /// Light: `#F2F2F7` (iOS system secondary). Dark: `#1B2129`.
    public static var backgroundSecondary: Color {
        Color("BackgroundSecondary", bundle: .module)
    }

    /// Tertiary background – e.g. toggle-track off state, subtle pills.
    /// Light: `#E5E5EA`. Dark: `#2A323D`.
    public static var backgroundTertiary: Color {
        Color("BackgroundTertiary", bundle: .module)
    }

    // MARK: Text

    /// Secondary text – subtitles, captions, timestamps, footers. Use it
    /// instead of the system `.secondary` / `.tertiary` label styles,
    /// which fall below the WCAG 2.2 AA 4.5:1 body-text ratio on the
    /// app's backgrounds and on the Aurora wash.
    ///
    /// Light `#595966`, dark `#B0B4BE`; Increase Contrast `#3F3F4A` /
    /// `#D0D4DE`. Reaches ≥ 4.5:1 on every opaque surface and on the
    /// Aurora wash at the ``StudAppAuroraWash`` opacities (checked by
    /// `AuroraContrastTests`). Disabled controls keep the system styles
    /// so they still read as disabled.
    public static var textSecondary: Color {
        Color("TextSecondary", bundle: .module)
    }

    // MARK: Semantic

    /// Semantic color for success states.
    public static var success: Color {
        Color("SemanticSuccess", bundle: .module)
    }

    /// The success shade for lettering on a surface, above all the text
    /// inside a tinted status pill.
    ///
    /// Light `#166534`, dark `#22C55E`. On its own 16 % wash `success`
    /// reaches only 2.75:1 in light mode; the signal colour keeps the fills
    /// and the icons, the lettering steps down. Dark mode already carries at
    /// 6.33:1 and is therefore unchanged. Increased contrast: `#14532D` /
    /// `#86EFAC`.
    public static var successOnSurface: Color {
        Color("SuccessOnSurface", bundle: .module)
    }

    /// Semantic color for warning states.
    public static var warning: Color {
        Color("SemanticWarning", bundle: .module)
    }

    /// Semantic color for errors and destructive actions.
    public static var danger: Color {
        Color("SemanticDanger", bundle: .module)
    }

    /// The danger shade for lettering on a surface – error hints, failed
    /// sends, destructive rows, and the text inside a tinted status pill.
    ///
    /// Light `#B91C1C`, dark `#FFA39A`. `danger` itself is chosen to carry as
    /// an area and does not reach the text threshold on its own pale wash;
    /// the signal colour keeps the fills and the icons. Increased contrast:
    /// `#991B1B` / `#FFC9C2`.
    public static var dangerOnSurface: Color {
        Color("DangerOnSurface", bundle: .module)
    }

    /// Semantic color for informational states.
    public static var info: Color {
        Color("SemanticInfo", bundle: .module)
    }

    /// The informational shade for lettering on a surface, above all the
    /// text inside a tinted status pill.
    ///
    /// Light `#0369A1`, dark `#38BDF8`. Same reason as `successOnSurface`:
    /// `info` on its own 16 % wash reaches 2.36:1 in light mode, while dark
    /// mode carries at 6.66:1 and stays as it is. Increased contrast:
    /// `#075985` / `#7DD3FC`.
    public static var infoOnSurface: Color {
        Color("InfoOnSurface", bundle: .module)
    }

    // MARK: Course tones (from the active colour scheme)

    /// The nine course tones of the active colour scheme, in Stud.IP
    /// colour-group order.
    public static var coursePalette: [Color] {
        (0 ..< 9).map { index in self.courseTone(index) }
    }

    /// A course tone derived from a stable ID, for courses whose Stud.IP
    /// colour group is not known yet. The same course always gets the
    /// same tone within a scheme.
    public static func color(forCourseID id: String) -> Color {
        self.courseTone(self.colourGroup(forCourseID: id))
    }

    /// Colour group a course falls back to without a Stud.IP group: stable per id.
    static func colourGroup(forCourseID id: String) -> Int {
        id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 9
    }

    /// Tone for a Stud.IP colour group (`seminar_user.gruppe`, 0–8) in the
    /// active colour scheme: the group decides which tone, the scheme
    /// decides the tone. `nil` or any other value – e.g. a personal
    /// timetable entry – renders in the accent fill.
    public static func courseGroupColor(_ group: Int?) -> Color {
        guard let group, (0 ..< 9).contains(group) else { return self.accent }
        return self.courseTone(group)
    }

    /// Black or white, whichever reads better on the tone of `group`
    /// (≥ 4.5:1 for every tone), so a tone is shown as itself.
    public static func courseTextColor(_ group: Int?) -> Color {
        StudAppActiveColorScheme.dynamic { scheme, _, _ in
            guard let tone = scheme.courseTone(group) ?? scheme.courseTone(0) else { return 0xFFFFFF }
            return StudAppColorScheme.prefersDarkText(on: tone) ? 0x000000 : 0xFFFFFF
        }
    }

    /// Text colour for a course tone picked by ``color(forCourseID:)``.
    public static func courseTextColor(forCourseID id: String) -> Color {
        self.courseTextColor(self.colourGroup(forCourseID: id))
    }

    private static func courseTone(_ index: Int) -> Color {
        StudAppActiveColorScheme.dynamic { scheme, _, _ in scheme.courseTone(index) ?? scheme.fill.light }
    }
}

// MARK: - Scheme band

/// The band of the active colour scheme – Aurora by default, the
/// signature that mirrors the `--aurora` token of the project website.
///
/// **Use sparingly** – bands are high-saturation by design and earn
/// their place on rims, bars, the small brand mark and hero areas.
/// Do **not** use as a button background or behind body copy.
public enum StudAppGradient {
    /// The active scheme's band along the 135° axis (top-leading to
    /// bottom-trailing), sampled at five evenly spaced stops so bands of
    /// any length share one shape. Follows scheme switches.
    public static var band: LinearGradient {
        LinearGradient(
            stops: (0 ..< 5).map { index in
                .init(color: bandColor(at: Double(index) / 4), location: Double(index) / 4)
            },
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// The band's colour at `position` (0…1), interpolated between its stops.
    static func bandColor(at position: Double) -> Color {
        StudAppActiveColorScheme.dynamic { scheme, _, _ in self.sample(scheme.band, at: position) }
    }

    static func sample(_ band: [UInt32], at position: Double) -> UInt32 {
        guard band.count > 1 else { return band.first ?? 0x5D3DC0 }
        let scaled = max(0, min(1, position)) * Double(band.count - 1)
        let lower = Int(scaled.rounded(.down))
        let upper = min(lower + 1, band.count - 1)
        return RGB(hex: band[lower]).mixed(with: RGB(hex: band[upper]), fraction: scaled - Double(lower)).hex
    }
}

/// Opacity of ``StudAppGradient/band`` behind text, per surface.
///
/// The wash is the brand look, but no text may sit on its bright
/// (turquoise, green, yellow) parts at full strength. Each value is
/// capped so primary text and ``StudAppColor/textSecondary`` keep
/// ≥ 4.5:1 on every point of the gradient composited over
/// ``StudAppColor/background`` (checked by `AuroraContrastTests`).
public enum StudAppAuroraWash {
    /// Bottom edit-mode bar – primary text only.
    public static let editBar = 0.45

    /// Top 180 pt of sheets, where form section headers sit.
    public static let sheetTop = 0.18
}

// MARK: - Typography

/// Typography presets – Lato as the brand family, SF Mono for code.
/// Lato Regular for body copy, Lato Bold for headings + emphasis. Each
/// preset is anchored to a Dynamic Type text style via `relativeTo:`
/// so the font scales with the user's preferred content size up to the
/// largest Accessibility size. The PostScript family is `LatoLatin-…`;
/// the four weights ship in `App/Resources/Fonts/` and are registered
/// through `Config/Info.plist` `UIAppFonts`.
///
/// Lato ships only Regular + Bold (plus matching italics). Heavier weight
/// requests (`.semibold`, `.medium`, `.heavy`, `.black`) resolve to Lato
/// Bold; lighter ones (`.regular`, `.light`, `.thin`) to Lato Regular.
public enum StudAppFont {
    // PostScript family names of the bundled Lato faces.
    private static let regularName = "LatoLatin-Regular"
    private static let boldName = "LatoLatin-Bold"
    private static let italicName = "LatoLatin-Italic"
    private static let boldItalicName = "LatoLatin-BoldItalic"

    // MARK: Semantic ladder (matches the SF text-style sizes)

    /// Bold, 34 pt, scales with `.largeTitle`.
    public static let largeTitle = Font.custom(boldName, size: 34, relativeTo: .largeTitle)
    /// Bold, 28 pt, scales with `.title`.
    public static let title = Font.custom(boldName, size: 28, relativeTo: .title)
    /// Bold, 22 pt, scales with `.title2`.
    public static let title2 = Font.custom(boldName, size: 22, relativeTo: .title2)
    /// Bold, 20 pt, scales with `.title3`.
    public static let title3 = Font.custom(boldName, size: 20, relativeTo: .title3)
    /// Bold, 17 pt, scales with `.headline`.
    public static let headline = Font.custom(boldName, size: 17, relativeTo: .headline)
    /// Regular, 17 pt, scales with `.body`.
    public static let body = Font.custom(regularName, size: 17, relativeTo: .body)
    /// Regular, 16 pt, scales with `.callout`.
    public static let callout = Font.custom(regularName, size: 16, relativeTo: .callout)
    /// Regular, 15 pt, scales with `.subheadline`.
    public static let subheadline = Font.custom(regularName, size: 15, relativeTo: .subheadline)
    /// Regular, 13 pt, scales with `.footnote`.
    public static let footnote = Font.custom(regularName, size: 13, relativeTo: .footnote)
    /// Regular, 12 pt, scales with `.caption`.
    public static let caption = Font.custom(regularName, size: 12, relativeTo: .caption)
    /// Regular, 11 pt, scales with `.caption2`.
    public static let caption2 = Font.custom(regularName, size: 11, relativeTo: .caption2)

    /// Monospaced code blocks keep SF Mono – Lato has no mono weight.
    public static let code = Font.system(.body, design: .monospaced)

    // MARK: Flexible builder

    /// A scaling Lato font at an explicit point size and weight.
    ///
    /// The weight collapses onto Lato's two real faces (Bold for
    /// medium/semibold/heavy/black, Regular otherwise). Dynamic Type
    /// scaling is anchored to the text style nearest the requested size,
    /// so callers keep their visual hierarchy while text still grows with
    /// the user's preferred content size.
    public static func lato(
        size: CGFloat,
        weight: Font.Weight = .regular,
        italic: Bool = false
    ) -> Font {
        Font.custom(
            self.faceName(weight: weight, italic: italic),
            size: size,
            relativeTo: self.textStyle(forSize: size)
        )
    }

    /// ``lato(size:weight:italic:)`` scaling with a given text style, for
    /// text drawn at a fraction of its regular size that should still grow
    /// like the regular size does.
    public static func lato(
        size: CGFloat,
        weight: Font.Weight = .regular,
        italic: Bool = false,
        relativeTo style: Font.TextStyle
    ) -> Font {
        Font.custom(self.faceName(weight: weight, italic: italic), size: size, relativeTo: style)
    }

    /// Resolves a weight + italic flag onto one of the four bundled faces.
    static func faceName(weight: Font.Weight, italic: Bool) -> String {
        let bold = switch weight {
        case .medium, .semibold, .bold, .heavy, .black:
            true
        default:
            false
        }
        switch (bold, italic) {
        case (true, true): return self.boldItalicName
        case (true, false): return self.boldName
        case (false, true): return self.italicName
        case (false, false): return self.regularName
        }
    }

    /// Upper point-size bound (exclusive) for each Dynamic Type anchor,
    /// ordered ascending. Sizes at or above the last bound use largeTitle.
    private static let textStyleBounds: [(upperBound: CGFloat, style: Font.TextStyle)] = [
        (11.5, .caption2),
        (12.5, .caption),
        (13.5, .footnote),
        (15.5, .subheadline),
        (16.5, .callout),
        (18.5, .body),
        (21, .title3),
        (25, .title2),
        (31, .title)
    ]

    /// Picks the Dynamic Type anchor whose default size is closest to the
    /// requested point size, so custom sizes keep scaling sensibly.
    private static func textStyle(forSize size: CGFloat) -> Font.TextStyle {
        self.textStyleBounds.first { size < $0.upperBound }?.style ?? .largeTitle
    }
}

// MARK: - Animation

/// Animation tokens.
public enum StudAppAnimation {
    /// 250 ms standard transition between states.
    public static let standard = Animation.easeInOut(duration: 0.25)

    /// Spring for layout changes.
    public static let spring = Animation.spring(response: 0.4, dampingFraction: 0.8)
}

// MARK: - Hit Targets

/// Minimum touch target sizes.
public enum HitTarget {
    /// Apple HIG minimum: 44x44 pt.
    public static let minimum: CGFloat = 44
}
