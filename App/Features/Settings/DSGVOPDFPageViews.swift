//
//  DSGVOPDFPageViews.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  SwiftUI views used by ``DSGVOPDFRenderer`` to render each PDF page.
//
//  Components:
//    - `DSGVOPDFHeaderBar` / `DSGVOPDFFooterBar`: brand chrome on every
//      page.
//    - `DSGVOPDFCoverContent`: the title page.
//    - `DSGVOPDFContentPage`: the generic content page with the
//      inline-flowing block stream.
//    - `DSGVOPDFSectionHeaderView`, `DSGVOPDFEmptyStateView`,
//      `DSGVOPDFCardView`: the three block variants.
//
//  Each view is `@MainActor` (transitively, via `View`) and rendered
//  through `ImageRenderer` into a CG PDF context.
//

import StudIpCore
import StudIpUI
import SwiftUI

// MARK: - SwiftUI Page Views

/// A complete PDF page with brand header, content, and footer.
struct DSGVOPDFPageView: View {
    let page: DSGVOPDFPage
    let pageNumber: Int
    let totalPages: Int

    var body: some View {
        VStack(spacing: 0) {
            DSGVOPDFHeaderBar()
            self.content
                .padding(.horizontal, pdfPageMargin)
                .padding(.top, pdfContentTopPadding)
                .padding(.bottom, pdfContentBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            DSGVOPDFFooterBar(pageNumber: self.pageNumber, totalPages: self.totalPages)
        }
        .background(Color.white)
        .frame(width: pdfPageSize.width, height: pdfPageSize.height)
    }

    @ViewBuilder
    private var content: some View {
        switch self.page {
        case let .cover(cover):
            DSGVOPDFCoverContent(cover: cover)
        case let .content(blocks):
            DSGVOPDFContentPage(blocks: blocks)
        }
    }
}

struct DSGVOPDFHeaderBar: View {
    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(StudAppColor.brand)
                .frame(height: 4)
            HStack {
                Text(verbatim: (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""))
                    .font(StudAppFont.lato(size: 15, weight: .bold))
                    .foregroundStyle(StudAppColor.brand)
                Spacer()
                Text(String(localized: "feat.settings.gdpr.header.subtitle"))
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .padding(.horizontal, pdfPageMargin)
            .padding(.vertical, 2)
            Divider()
        }
    }
}

struct DSGVOPDFFooterBar: View {
    let pageNumber: Int
    let totalPages: Int
    private let attribution = ProjectAttribution.current

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text(
                    String(
                        localized: "feat.settings.gdpr.footer.note \(self.attribution.copyrightYear) \(self.attribution.author)"
                    )
                )
                .font(StudAppFont.caption2)
                .foregroundStyle(StudAppColor.textSecondary)
                Spacer()
                Text(String(
                    format: String(localized: "feat.settings.gdpr.footer.page"),
                    self.pageNumber,
                    self.totalPages
                ))
                .font(StudAppFont.caption2)
                .foregroundStyle(StudAppColor.textSecondary)
            }
            .padding(.horizontal, pdfPageMargin)
            .padding(.vertical, 2)
        }
    }
}

struct DSGVOPDFCoverContent: View {
    let cover: DSGVOPDFCover

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(localized: "feat.settings.gdpr.cover.title"))
                    .font(StudAppFont.lato(size: 34, weight: .bold))
                    .foregroundStyle(.primary)
                Text(String(localized: "feat.settings.gdpr.cover.subtitle"))
                    .font(StudAppFont.lato(size: 20))
                    .foregroundStyle(StudAppColor.brand)
            }

            VStack(alignment: .leading, spacing: 1) {
                self.coverRow(
                    label: String(localized: "feat.settings.gdpr.cover.row.created"),
                    value: dateTimeString(self.cover.exportedAt)
                )
                self.coverRow(label: String(localized: "feat.settings.gdpr.cover.row.org"), value: self.cover.orgId)
                self.coverRow(
                    label: String(localized: "feat.settings.gdpr.cover.row.format"),
                    value: "v\(self.cover.formatVersion)"
                )
            }
            .padding(Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StudAppColor.brand.opacity(0.06), in: RoundedRectangle(cornerRadius: Radius.card))

            Text(String(localized: "feat.settings.gdpr.cover.totals.header"))
                .font(StudAppFont.headline)
                .foregroundStyle(.primary)

            VStack(spacing: 1) {
                ForEach(Array(self.cover.totals.enumerated()), id: \.offset) { _, t in
                    HStack {
                        Text(verbatim: t.label)
                            .font(StudAppFont.subheadline)
                        Spacer()
                        Text(verbatim: "\(t.count)")
                            .font(.system(.subheadline, design: .monospaced))
                            .foregroundStyle(StudAppColor.textSecondary)
                    }
                }
            }

            Divider()

            Text(String(localized: "feat.settings.gdpr.cover.exclusions.header"))
                .font(StudAppFont.headline)
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: Spacing.xs) {
                ForEach(Array(self.cover.exclusions.enumerated()), id: \.offset) { _, x in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: x.label)
                            .font(StudAppFont.lato(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(verbatim: x.reason)
                            .font(StudAppFont.caption)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func coverRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: label)
                .font(StudAppFont.lato(size: 15, weight: .semibold))
                .foregroundStyle(StudAppColor.textSecondary)
                .frame(width: 140, alignment: .leading)
            Text(verbatim: value)
                .font(StudAppFont.subheadline)
                .foregroundStyle(.primary)
        }
    }
}

/// Generic content page – renders a block stream vertically.
/// Per block the top spacing is set context-dependent via
/// ``spacingBefore(_:after:)``: 0 for the first block on the page,
/// ``pdfSectionGap`` before a subheading, otherwise ``pdfBlockSpacing``.
/// Identical logic to ``paginate(blocks:)`` – render heights match
/// the computed budgets.
struct DSGVOPDFContentPage: View {
    let blocks: [DSGVOPDFContentBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(self.blocks.enumerated()), id: \.offset) { idx, block in
                let previous: DSGVOPDFContentBlock? = idx == 0 ? nil : self.blocks[idx - 1]
                Group {
                    switch block {
                    case let .sectionHeader(h):
                        DSGVOPDFSectionHeaderView(header: h)
                    case let .card(c):
                        DSGVOPDFCardView(card: c)
                    case .emptyState:
                        DSGVOPDFEmptyStateView()
                    }
                }
                .padding(.top, spacingBefore(block, after: previous))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Subheading of a section – title + subtitle + brand rule.
/// One of the places where the app's brand styling shows through
/// in the interior pages.
struct DSGVOPDFSectionHeaderView: View {
    let header: DSGVOPDFSectionHeader

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: self.header.title)
                .font(StudAppFont.lato(size: 20, weight: .semibold))
                .foregroundStyle(.primary)
            Text(verbatim: self.header.subtitle)
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle()
                .fill(StudAppColor.brand)
                .frame(height: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Empty state of a section (e.g. "No messages"). Container-less
/// and left-aligned – deliberately no colored box.
struct DSGVOPDFEmptyStateView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "feat.settings.gdpr.empty.title"))
                .font(StudAppFont.lato(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
            Text(String(localized: "feat.settings.gdpr.empty.detail"))
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// List entry – deliberately container-free: bold title at the top,
/// indented key-value rows below it. No border, no padding wrapper,
/// no colored background.
struct DSGVOPDFCardView: View {
    let card: DSGVOPDFCard

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: self.card.title)
                .font(StudAppFont.lato(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 1) {
                ForEach(self.card.rows) { row in
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                        Text(verbatim: row.label)
                            .font(StudAppFont.lato(size: 12, weight: .semibold))
                            .foregroundStyle(StudAppColor.textSecondary)
                            .frame(width: 110, alignment: .leading)
                        Text(verbatim: row.value)
                            .font(StudAppFont.caption)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
    #Preview("DSGVO PDF – Cover") {
        DSGVOPDFPageView(
            page: .cover(DSGVOPDFCover(
                exportedAt: Date(),
                orgId: "campus",
                formatVersion: 1,
                totals: [
                    .init(label: "Profil", count: 1),
                    .init(label: "Eingeschriebene Veranstaltungen", count: 12),
                    .init(label: "Nachrichten", count: 23),
                    .init(label: "Geöffnete Dateien", count: 18),
                    .init(label: "App-Einstellungen", count: 1)
                ],
                exclusions: [
                    .init(
                        label: "Tokens / Auth-Material",
                        reason: "Authentifizierungs-Material; keine personen­bezogenen Daten."
                    ),
                    .init(
                        label: "Veranstaltungs-Inhalte",
                        reason: "Institutionelle Inhalte der Hochschule, kein User-Spezifikum."
                    )
                ]
            )),
            pageNumber: 1,
            totalPages: 4
        )
    }

    #Preview("DSGVO PDF – Inline content") {
        DSGVOPDFPageView(
            page: .content([
                .sectionHeader(.init(
                    title: "Profil",
                    subtitle: "Stamm­daten deines Stud.IP-Kontos."
                )),
                .card(.init(id: "u1", title: "Erika Musterfrau", rows: [
                    .init(label: "Username", value: "musterfrau"),
                    .init(label: "Rolle", value: "student"),
                    .init(label: "E-Mail", value: "erika@example.org")
                ])),
                .sectionHeader(.init(
                    title: "Eingeschriebene Veranstaltungen",
                    subtitle: "Mitgliedschaften – nur die Tatsache, keine Veranstaltungs-Inhalte."
                )),
                .card(.init(id: "c1", title: "Einführung in die Informatik", rows: [
                    .init(label: "Veranstaltungs-ID", value: "abc-123-def-456")
                ])),
                .card(.init(id: "c2", title: "Lineare Algebra II", rows: [
                    .init(label: "Veranstaltungs-ID", value: "ghi-789-jkl-012")
                ]))
            ]),
            pageNumber: 2,
            totalPages: 4
        )
    }
#endif
