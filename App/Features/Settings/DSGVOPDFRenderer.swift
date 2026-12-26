//
//  DSGVOPDFRenderer.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Renders an `ExportBundle` from ``DSGVODataExporter`` into an A4 PDF
//  in the app's corporate design.
//
//  GDPR narrowing (see `DSGVODataExporter.swift` header): the PDF only
//  shows personal content and the app settings the user has set. On
//  the cover page, a block "What is *not* in this export and why"
//  explains which cached institutional content (semesters, event
//  details, announcements, file catalog) is deliberately left out –
//  the user can find it on the Stud.IP web UI.
//
//  Pipeline (inline pagination):
//    1. Cover page once at the top.
//    2. All sections are concatenated into a **flat block stream**
//       (section header -> cards / empty state -> next section
//       header -> ...); each block is measured at its real height via
//       `UIHostingController.sizeThatFits(in:)`.
//    3. Greedy pack: blocks are packed onto pages as long as the
//       budget allows. Sections *flow* continuously – a new page is
//       only started when the next block no longer fits on the
//       current sheet, NOT because a new section starts.
//    4. Per page, `DSGVOPDFPageView` builds a SwiftUI view with brand
//       header, content, and footer including a page counter.
//    5. `ImageRenderer.render` pipes each page into a CG PDF context
//       (`CGContext(consumer:mediaBox:_:)`).
//
//  Constraints:
//    - orgId scoped (no tenant leak; bundle is already org-scoped
//      from the exporter).
//    - PDF text remains SwiftUI text, so it stays selectable and
//      readable through screen readers / PDF-reader accessibility
//      (no bitmap drawing).
//    - Lean code, one use site; therefore inline in the app target,
//      not its own SPM package.
//

import CoreGraphics
import StudIpCore
import StudIpUI
import SwiftUI
import UIKit

/// A4 in points (1 pt = 1/72 inch). 210 mm x 297 mm.
let pdfPageSize = CGSize(width: 595, height: 842)

/// Page margin – 36 pt is roughly 12.7 mm. Saves paper while staying
/// print-safe (all standard printer models print to >= 5 mm margin).
let pdfPageMargin: CGFloat = 36

/// Content width per page – mediabox width minus twice the margin.
let pdfContentWidth: CGFloat = pdfPageSize.width - 2 * pdfPageMargin

/// Top brand bar (brand rule + wordmark + divider). Constant.
/// 4 pt brand stripe + 30 pt HStack (2+~26+2) + 1 pt divider.
let pdfHeaderBarHeight: CGFloat = 4 + 30 + 1

/// Bottom footer bar (divider + caption line).
/// 1 pt divider + 22 pt HStack (2+~18+2).
let pdfFooterBarHeight: CGFloat = 1 + 22

/// Top padding between header bar and first content block (10 pt –
/// a bit more air than at the page bottom so content doesn't stick to
/// the brand stripe).
let pdfContentTopPadding: CGFloat = 10

/// Bottom padding between last content block and footer bar.
/// Tight – save paper.
let pdfContentBottomPadding: CGFloat = 6

/// Safety reserve per page so minimal render drift (subpixel rounding
/// at `ImageRenderer.scale = 2`) doesn't push the last entry into the
/// footer divider.
let pdfBottomSafetyMargin: CGFloat = Spacing.xs

/// Total content area per page available for block packing (after
/// subtracting header, footer, padding, and safety reserve). No
/// pre-allocated section-header slot – headers are themselves blocks
/// in the stream.
let pdfContentBudget: CGFloat = pdfPageSize.height
    - pdfHeaderBarHeight
    - pdfFooterBarHeight
    - pdfContentTopPadding
    - pdfContentBottomPadding
    - pdfBottomSafetyMargin

/// Vertical spacing between two normal blocks (list entry -> list
/// entry, or section header -> first card). Tight – the bold titles
/// and brand stripe under section headlines provide visual separation.
let pdfBlockSpacing: CGFloat = Spacing.xs

/// Additional spacing *before* a new subheading when the same page
/// already has content ("a bit more space between topic blocks, but
/// only normal heading spacing"). Not applied at the top of a page –
/// otherwise the header would shift down unnecessarily.
let pdfSectionGap: CGFloat = Spacing.m

// MARK: - Renderer

/// Renders a GDPR `ExportBundle` into an A4 PDF in the app's brand
/// design.
///
/// A single ``renderPDF(bundle:onProgress:)`` call produces a complete,
/// multi-page PDF – the caller writes the bytes to a temp file URL
/// and passes it to a `UIActivityViewController`.
@MainActor
struct DSGVOPDFRenderer {
    /// Produces the PDF bytes for the given bundle. Yields between pages so
    /// the main actor stays responsive and reports progress in `0...1`.
    func renderPDF(bundle: ExportBundle, onProgress: (Double) -> Void = { _ in }) async -> Data {
        let pages = await buildPages(from: bundle)
        let total = pages.count

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData) else {
            return Data()
        }
        var mediaBox = CGRect(origin: .zero, size: pdfPageSize)
        guard let pdfContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }

        for (index, page) in pages.enumerated() {
            self.renderPage(
                page: page,
                pageNumber: index + 1,
                totalPages: total,
                into: pdfContext
            )
            onProgress(Double(index + 1) / Double(max(total, 1)))
            await Task.yield()
        }
        pdfContext.closePDF()
        return pdfData as Data
    }

    private func renderPage(
        page: DSGVOPDFPage,
        pageNumber: Int,
        totalPages: Int,
        into pdfContext: CGContext
    ) {
        let view = DSGVOPDFPageView(
            page: page,
            pageNumber: pageNumber,
            totalPages: totalPages
        )
        .frame(width: pdfPageSize.width, height: pdfPageSize.height)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(pdfPageSize)
        renderer.scale = 2.0

        renderer.render { _, drawingAction in
            pdfContext.beginPDFPage(nil)
            drawingAction(pdfContext)
            pdfContext.endPDFPage()
        }
    }
}

// MARK: - Page Model

/// One logical PDF page. The cover page is its own variant
/// (title-page styling); all following pages are generic content
/// pages with a stream of inline-flowing blocks.
enum DSGVOPDFPage {
    case cover(DSGVOPDFCover)
    case content([DSGVOPDFContentBlock])
}

struct DSGVOPDFCover {
    let exportedAt: Date
    let orgId: String
    let formatVersion: Int
    let totals: [DSGVOPDFSectionTotal]
    let exclusions: [DSGVOPDFExclusion]
}

struct DSGVOPDFSectionTotal {
    let label: String
    let count: Int
}

/// "What is not in this export and why" – one entry per excluded
/// block with reasoning.
struct DSGVOPDFExclusion {
    let label: String
    let reason: String
}

/// A single block in the inline pagination stream of a content page.
enum DSGVOPDFContentBlock {
    case sectionHeader(DSGVOPDFSectionHeader)
    case card(DSGVOPDFCard)
    case emptyState
}

struct DSGVOPDFSectionHeader {
    let title: String
    let subtitle: String
}

struct DSGVOPDFCard: Identifiable {
    let id: String
    let title: String
    let rows: [DSGVOPDFRow]
}

struct DSGVOPDFRow: Identifiable {
    let id = UUID()
    let label: String
    let value: String
}
