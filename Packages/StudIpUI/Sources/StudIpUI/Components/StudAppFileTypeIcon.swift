//
//  StudAppFileTypeIcon.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Single source of truth for MIME-type-based file icons.
//
//  `RecentFilesWidget`, `RecentFilesOverviewView` and `FolderTreeView`
//  all use this component; it centralises the mapping so a file type looks **identical**
//  everywhere.
//
//  Convention:
//    - **PDF** uses the Stud.IP standard asset `bib-pdf`
//      (``StudAppSymbol/bibPdf``) – template rendering, brand-tinted
//      like all Stud.IP icons in the app. Source:
//      `https://develop.studip.de/studip/assets/images/icons/blue/bib-pdf.svg`.
//    - Other buckets (image / audio / video / office / archive / text /
//      generic) currently use SF Symbols, also brand-tinted. As soon
//      as Stud.IP counterpart icons are ported, the respective case
//      switches to `StudAppIcon(.bibImage)` etc.
//

import SwiftUI

/// MIME-type-based file icon – universally usable in lists, cards,
/// widgets. Returns a coloured SF Symbol matching the MIME bucket;
/// PDFs are explicitly red as in iOS Files / Mail.
public struct StudAppFileTypeIcon: View {
    private let mimeType: String
    private let style: Style

    /// Visual variant.
    public enum Style {
        /// Large icon (list-row standard, ~24 pt). Plain on a
        /// transparent background, colour carried by the bucket.
        /// Used in folder-tree lists and the recent-files overview.
        case listRow

        /// Compact icon (widget, ~14 pt) with a filled brand
        /// background. Background comes from the bucket colour
        /// mapping. Used in the `RecentFilesWidget`.
        case widgetTile

        /// Large cover style – e.g. for the file-detail preview
        /// header. Reserved for future use by `FilePreviewSheet`.
        case coverLarge
    }

    /// Creates an icon for the MIME type in the given style.
    public init(mimeType: String, style: Style = .listRow) {
        self.mimeType = mimeType
        self.style = style
    }

    /// The icon for the MIME bucket, rendered in the selected style.
    public var body: some View {
        let bucket = FileTypeBucket.from(mimeType: self.mimeType)
        switch self.style {
        case .listRow:
            // Soft brand-tinted tile (`accentSoft`) + brand-coloured
            // icon – same iconography pattern as section icons in
            // detail views. `accentSoft` is the dedicated Light/Dark
            // surface token (light #EFEBFB, dark #1E1735) so the tile
            // stays clearly visible in both modes without resorting
            // to a low-opacity overlay that disappears against the
            // dark mode anthracite background.
            self.iconView(for: bucket)
                .frame(width: 18, height: 18)
                .foregroundStyle(StudAppColor.accentOnSoft)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(StudAppColor.accentSoft)
                )
                .accessibilityHidden(true)

        case .widgetTile:
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(StudAppColor.brand)
                self.iconView(for: bucket)
                    .frame(width: 16, height: 16)
                    .foregroundStyle(.white)
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)

        case .coverLarge:
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(StudAppColor.brand.opacity(0.15))
                self.iconView(for: bucket)
                    .frame(width: 36, height: 36)
                    .foregroundStyle(StudAppColor.brand)
            }
            .frame(width: 72, height: 72)
            .accessibilityHidden(true)
        }
    }

    /// Returns the matching icon subview for a bucket – Stud.IP custom
    /// asset where available, otherwise an SF Symbol fallback. Both
    /// are tinted by the caller with `.foregroundStyle(...)`.
    @ViewBuilder
    private func iconView(for bucket: FileTypeBucket) -> some View {
        switch bucket.iconSource {
        case let .studipAsset(symbol):
            StudAppIcon(symbol)
        case let .sfSymbol(name):
            Image(systemName: name)
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
    }
}

/// MIME bucket → SF Symbol + colour. Single source of truth for the
/// visual identity of a file type in the app UI.
///
/// PDF is **deliberately** carried as its own bucket with
/// `StudAppColor.danger` (red) – that is the established mental map
/// (Apple Mail / Files, Adobe Reader, browser download lists) and
/// makes PDFs instantly recognisable in a mixed list.
public enum FileTypeBucket {
    case pdf
    case image
    case audio
    case video
    case archive
    case officeWord
    case officeExcel
    case officePowerPoint
    case text
    case generic

    /// Maps a MIME-type string to a bucket. Accepts both canonical
    /// values (`application/pdf`) and Stud.IP-specific spellings
    /// (`application/x-pdf`).
    public static func from(mimeType: String) -> FileTypeBucket {
        let lower = mimeType.lowercased()

        // PDF – own bucket, uniformly red.
        if lower == "application/pdf" || lower == "application/x-pdf" {
            return .pdf
        }

        // Wildcard prefixes (must come before office detection so
        // `image/*` reliably matches).
        if lower.hasPrefix("image/") { return .image }
        if lower.hasPrefix("audio/") { return .audio }
        if lower.hasPrefix("video/") { return .video }
        if lower.hasPrefix("text/") { return .text }

        // Microsoft Office (both legacy binary formats and modern
        // Office Open XML variants).
        switch lower {
        case "application/msword",
             "application/vnd.openxmlformats-officedocument.wordprocessingml.document":
            return .officeWord
        case "application/vnd.ms-excel",
             "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet":
            return .officeExcel
        case "application/vnd.ms-powerpoint",
             "application/vnd.openxmlformats-officedocument.presentationml.presentation":
            return .officePowerPoint
        // Archives.
        case "application/zip",
             "application/x-zip-compressed",
             "application/x-tar",
             "application/x-gzip",
             "application/x-7z-compressed",
             "application/x-rar-compressed":
            return .archive
        default:
            return .generic
        }
    }

    /// Source of the icon: either a Stud.IP custom asset or an SF
    /// Symbol fallback while the Stud.IP counterpart has not yet been
    /// ported.
    public enum IconSource {
        case studipAsset(StudAppSymbol)
        case sfSymbol(String)
    }

    /// Bucket → icon source mapping.
    /// **PDF** uses the Stud.IP asset `bib-pdf`; all other buckets
    /// currently use SF Symbols. Once Stud.IP counterparts are
    /// available (`bib-image`, `bib-audio`, `bib-video`,
    /// `bib-archive`, `bib-doc`, `bib-spreadsheet`,
    /// `bib-presentation`, `bib-text`, `bib-generic`), switch each
    /// bucket over to `.studipAsset(...)`.
    public var iconSource: IconSource {
        switch self {
        case .pdf: .studipAsset(.bibPdf)
        case .image: .sfSymbol("photo")
        case .audio: .sfSymbol("music.note")
        case .video: .sfSymbol("film")
        case .archive: .sfSymbol("doc.zipper")
        case .officeWord: .sfSymbol("doc.text.fill")
        case .officeExcel: .sfSymbol("tablecells.fill")
        case .officePowerPoint: .sfSymbol("rectangle.on.rectangle.fill")
        case .text: .sfSymbol("doc.text")
        case .generic: .sfSymbol("doc")
        }
    }
}

// MARK: - Previews

#Preview("List-Row Style") {
    VStack(alignment: .leading, spacing: 16) {
        ForEach([
            "application/pdf",
            "image/jpeg",
            "audio/mpeg",
            "video/mp4",
            "application/zip",
            "application/msword",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "application/vnd.ms-powerpoint",
            "text/plain",
            "application/octet-stream"
        ], id: \.self) { mime in
            HStack {
                StudAppFileTypeIcon(mimeType: mime, style: .listRow)
                Text(verbatim: mime)
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
    }
    .padding()
}

#Preview("Widget-Tile Style") {
    HStack(spacing: 12) {
        StudAppFileTypeIcon(mimeType: "application/pdf", style: .widgetTile)
        StudAppFileTypeIcon(mimeType: "image/jpeg", style: .widgetTile)
        StudAppFileTypeIcon(mimeType: "video/mp4", style: .widgetTile)
        StudAppFileTypeIcon(mimeType: "application/octet-stream", style: .widgetTile)
    }
    .padding()
}

#Preview("Cover-Large Style (PDF)") {
    StudAppFileTypeIcon(mimeType: "application/pdf", style: .coverLarge)
        .padding()
}
