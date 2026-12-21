//
//  Symbols.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Central symbol catalog (hybrid icon stack: SF Symbols for UI
//  chrome + Stud.IP SVG set for domain icons).
//
//  Asset source for the Stud.IP SVG set:
//    `studip-6.2/public/assets/images/icons/black/<name>.svg`
//    (GPL-2.0+). See the copy script in the design session log.
//
//  License of the Stud.IP icon set: GPL-2.0-or-later (compatible with
//  the app's GPL-3.0-or-later). Listed in `THIRD-PARTY-NOTICES`.
//

import SwiftUI

/// Stud.IP domain icons from the asset catalog.
///
/// Usage via StudAppIcon:
/// `swift
/// StudAppIcon(.schedule)
///     .frame(width: 22, height: 22)
///     .foregroundStyle(StudAppColor.brand)
/// `
public enum StudAppSymbol: String, Sendable, CaseIterable {
    /// Tab bar – events.
    case schedule = "studip-schedule"

    /// Tab bar – files.
    case files = "studip-files"

    /// Tab bar – messages (no unread).
    case mail = "studip-mail"

    /// Tab bar – messages (unread). The
    /// **shape** changes (not only the color) between `mail` and `inbox` to
    /// distinguish state.
    case inbox = "studip-inbox"

    /// Tab bar – courses (Stud.IP term "Veranstaltungen" / seminar).
    case seminar = "studip-seminar"

    /// Tab bar – settings.
    case settings = "studip-settings"

    /// Top bar – classic home icon.
    case home = "studip-home"

    /// Top bar – alternative home variant (`home2` is the "open home cover" action).
    case home2 = "studip-home2"

    /// Home-cover top bar – sidebar / tab quick access.
    case sidebar = "studip-sidebar"

    /// Announcements / news.
    case news = "studip-news"

    /// Filled material folder (Stud.IP-specific, with content).
    case folderFull = "studip-folder-full"

    /// Stud.IP "topic" icon – used by the course detail "description"
    /// widget header.
    case topic = "studip-topic"

    /// PDF document – Stud.IP file-type icon. Used by
    /// `StudAppFileTypeIcon` for PDFs (matches the Stud.IP web UI's
    /// `bib-pdf` asset). Other file-type buckets fall back to
    /// SF Symbols until their `bib-*` counterparts are imported
    /// (see the iconSource comment in `StudAppFileTypeIcon`).
    case bibPdf = "studip-bib-pdf"

    /// Stud.IP printer icon – used by the schedule "print" action.
    /// Source: `studip/public/assets/images/icons/black/print.svg`.
    /// Template-tinted, same convention as the tab-bar icons.
    case print = "studip-print"

    // MARK: - Header action menu

    //
    // Assets imported from `studip/public/assets/images/icons/black/
    // <slug>.svg` into `Resources/Assets.xcassets/studip-<slug>.imageset/`.
    // The case `rawValue` always matches `"studip-<slug>"`. Templates
    // render in the caller's foreground style.

    /// Header menu trigger – Stud.IP `action.svg`.
    case action = "studip-action"

    /// "Mark as read" – Stud.IP `accept.svg` (checkmark).
    case accept = "studip-accept"

    /// "Select" – Stud.IP `check-circle.svg` (note the hyphen – that's
    /// the upstream slug).
    case checkCircle = "studip-check-circle"

    /// "Show past items" – Stud.IP `archive2.svg`.
    case archive2 = "studip-archive2"

    /// "Show archive" – Stud.IP `archive3.svg`.
    case archive3 = "studip-archive3"

    /// "Add" / "Add widget" – Stud.IP `add.svg`.
    case add = "studip-add"

    /// "Notification" / "Write announcement" – Stud.IP `notification.svg`
    /// (bell).
    case notification = "studip-notification"

    /// Sort indicator – Stud.IP `arr_1sort.svg`.
    case sort = "studip-arr_1sort"

    /// "Schnellzugriff bearbeiten" / generic Customise – Stud.IP
    /// `tools.svg` (wrench).
    case tools = "studip-tools"

    /// Alternate settings glyph (slider-style) – Stud.IP `settings2.svg`.
    case settings2 = "studip-settings2"

    /// Rundmail trigger – Stud.IP `mail` envelope as outline (3 pt
    /// stroke), with a filled "+" glyph inside the envelope body
    /// (right of center). Derived SVG; lives only in the app, no
    /// upstream equivalent. The outline + inside-plus reading is
    /// clearly distinguishable from the regular `.mail` glyph in
    /// a 17 pt Menu-row context.
    case mailMulti = "studip-mail-multi"

    /// Two-persons silhouette – Stud.IP `persons2.svg`. Used for the
    /// Schnellzugriff "TN-Liste" quick-action.
    case persons2 = "studip-persons2"

    // MARK: - Course tools (CourseDetail "Weitere Werkzeuge" card)

    //
    // Imported from `studip/public/assets/images/icons/black/<slug>.svg`,
    // so the tools card uses the authentic Stud.IP glyphs users see on
    // the web side.

    /// Wiki tool – Stud.IP `wiki.svg`.
    case wiki = "studip-wiki"

    /// Courseware tool – Stud.IP `courseware.svg`.
    case courseware = "studip-courseware"

    /// Forum tool – Stud.IP `forum.svg`.
    case forum = "studip-forum"

    /// Evaluations / Umfragen tool – Stud.IP `evaluation.svg`.
    case evaluation = "studip-evaluation"

    // MARK: - Course detail destinations

    /// Single person – Stud.IP `person.svg`. Lecturers of a course.
    case person = "studip-person"

    /// Blubber chat – Stud.IP `blubber.svg`.
    case blubber = "studip-blubber"
}

/// SwiftUI wrapper for Stud.IP custom icons. Reads from the
/// `StudIpUI` resource bundle and renders as a tint template (the
/// tint color comes from the caller via `.foregroundStyle(...)`).
public struct StudAppIcon: View {
    private let symbol: StudAppSymbol

    /// Creates an icon view for the given Stud.IP symbol.
    public init(_ symbol: StudAppSymbol) {
        self.symbol = symbol
    }

    /// The symbol image rendered as a resizable template.
    public var body: some View {
        Image(self.symbol.rawValue, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
    }
}

public extension Image {
    /// Builds an `Image` from the Stud.IP icon set (asset catalog in
    /// the `StudIpUI` resource bundle). Useful when the calling API
    /// expects an `Image` (rather than a `View`) – e.g. `Label.icon`
    /// or `tabItem`.
    ///
    /// `renderingMode(.template)` lets the caller set the color via
    /// `.foregroundStyle(...)`.
    static func studApp(_ symbol: StudAppSymbol) -> Image {
        Image(symbol.rawValue, bundle: .module)
            .renderingMode(.template)
    }

    #if canImport(UIKit)
        /// A Stud.IP icon drawn at `pointSize`, for APIs that show an `Image`
        /// at its own size, such as tab items: the assets are 16 pt vectors
        /// and would stay that small there. Drawn from the vector, so it stays
        /// sharp; a template, so the selected-tab tint applies.
        static func studApp(_ symbol: StudAppSymbol, pointSize: CGFloat) -> Image {
            guard let vector = UIImage(named: symbol.rawValue, in: .module, compatibleWith: nil) else {
                return self.studApp(symbol)
            }
            let size = CGSize(width: pointSize, height: pointSize)
            let drawn = UIGraphicsImageRenderer(size: size).image { _ in
                vector.draw(in: CGRect(origin: .zero, size: size))
            }
            return Image(uiImage: drawn.withRenderingMode(.alwaysTemplate))
        }
    #endif
}

#if DEBUG

    #Preview("All Stud.IP icons") {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: Spacing.l) {
            ForEach(StudAppSymbol.allCases, id: \.self) { symbol in
                VStack(spacing: Spacing.xs) {
                    StudAppIcon(symbol)
                        .frame(width: 28, height: 28)
                        .foregroundStyle(StudAppColor.brand)
                    Text(verbatim: symbol.rawValue.replacingOccurrences(of: "studip-", with: ""))
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
        }
        .padding()
    }

    #Preview("Stud.IP icons – dark") {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: Spacing.l) {
            ForEach(StudAppSymbol.allCases, id: \.self) { symbol in
                VStack(spacing: Spacing.xs) {
                    StudAppIcon(symbol)
                        .frame(width: 28, height: 28)
                        .foregroundStyle(StudAppColor.brand)
                    Text(verbatim: symbol.rawValue.replacingOccurrences(of: "studip-", with: ""))
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
        }
        .padding()
        .background(StudAppColor.background)
        .preferredColorScheme(.dark)
    }

#endif
