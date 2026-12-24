//
//  RecentFilesWidget.swift
//  App / Features / Home / Widgets
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Recent-files widget.
//
//  Layout:
//    - Header: `folder` icon + title "Recent files" + chevron
//    - Content: 3 files with `ft-icon--sm` (28 x 28 rounded square,
//      colored by MIME type) + title 15 Lato 600 + meta 12 secondary
//    - Empty: subtle hint "No files yet", or that they are loading
//

import StudIpCore
import StudIpUI
import SwiftUI

struct RecentFilesWidget: View {
    let files: [HomeRecentFile]
    var isLoading = false
    let onTap: () -> Void

    var body: some View {
        WidgetCard(
            title: "feat.home.recent_files.title",
            onTap: self.onTap
        ) {
            if self.files.isEmpty {
                Text(self.isLoading ? "feat.home.recent_files.loading" : "feat.home.recent_files.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .padding(.vertical, Spacing.xxs)
            } else {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(self.files) { file in
                        self.row(for: file)
                    }
                }
            }
        }
    }

    private func row(for file: HomeRecentFile) -> some View {
        HStack(spacing: Spacing.m) {
            self.mimeIcon(for: file.mimeType)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: file.title)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                StudAppRelativeTimestamp(date: file.openedAt, action: .opened)
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }

            Spacer()
        }
    }

    /// Icon and colour for a file type, from the SF Symbols.
    @ViewBuilder
    private func mimeIcon(for mimeType: String) -> some View {
        let (color, sfSymbol): (Color, String) = switch mimeType {
        case let m where m.starts(with: "image/"):
            (StudAppColor.coursePalette[0], "photo")
        case "application/pdf":
            (StudAppColor.danger, "doc.richtext")
        default:
            (StudAppColor.coursePalette[6], "doc.text")
        }

        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(color)
            Image(systemName: sfSymbol)
                .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                .foregroundStyle(.white)
        }
    }
}

#Preview("RecentFiles – Loaded") {
    RecentFilesWidget(
        files: [
            HomeRecentFile(
                id: "f1",
                title: "Vorlesung-Folien-04.pdf",
                mimeType: "application/pdf",
                openedAt: Date(timeIntervalSinceNow: -3_600)
            ),
            HomeRecentFile(
                id: "f2",
                title: "Foto-Vorlesung.jpg",
                mimeType: "image/jpeg",
                openedAt: Date(timeIntervalSinceNow: -7_200)
            )
        ],
        onTap: {}
    )
    .padding()
}

#Preview("RecentFiles – Empty") {
    RecentFilesWidget(files: [], onTap: {})
        .padding()
}
