//
//  SchedulePDFRenderer.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  PDF export of the timetable week view.
//
//  Stack:
//    - SwiftUI `ImageRenderer` (iOS 16+) returns a rendered raw
//      `UIImage` of the view.
//    - `UIGraphicsPDFRenderer` builds a single-page PDF in A4
//      landscape (842 x 595 pt @ 72 dpi) from it.
//    - The view is drawn into a fixed render size to keep the
//      layout reproducible – independent of the current
//      sim/device frame in which the timetable is shown when the
//      user taps "save".
//

import StudIpCore
import StudIpUI
import SwiftUI
import UIKit

enum SchedulePDFRenderer {
    /// A4 landscape in PostScript points (72 dpi).
    /// Apple: 1 pt = 1/72 inch. A4 = 210 mm x 297 mm = 8.27 in x
    /// 11.69 in = 595 x 842 pt; landscape = 842 x 595.
    static let a4LandscapeSize = CGSize(width: 842, height: 595)

    /// Inner margin (12 pt = ~4 mm) so the printer margin does not
    /// cut off the edge.
    static let pageMargin: CGFloat = 12

    /// Renders the week view into a single-page PDF (A4 landscape).
    ///
    /// - Parameters:
    ///   - model: render model – may also be `state == .loaded`
    ///     with an empty slot list (empty page).
    ///   - title: title for the PDF metadata + top header.
    /// - Returns: PDF bytes as `Data`. The caller writes them to a
    ///   temp file or into a share sheet.
    @MainActor
    static func renderWeekPDF(
        model: ScheduleWeekRenderModel,
        title: String
    ) -> Data {
        // The PDF path uses ``ScheduleWeekView``'s `pdfMode = true`:
        // - no ScrollView (ImageRenderer would otherwise render only the
        //   visible viewport → slots disappear),
        // - fixed column width instead of GeometryReader (offscreen
        //   geo.size can be 0 → empty week),
        // - reduced hour height so the grid fits A4 landscape.
        //
        // Day content width = A4 width - 2*margin - TimeGutterWidth,
        // passed to the view so it can lay out without `GeometryReader`.
        let daysContentWidth = self.a4LandscapeSize.width
            - 2 * self.pageMargin
            - ScheduleWeekLayout.timeGutterWidth

        // Title line (semester) above the grid: 24 pt header + 56 pt
        // weekday row + 480 pt grid still fit the 571 pt inner height.
        let view = VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: title)
                .font(StudAppFont.headline)
                .frame(height: 24, alignment: .leading)
            ScheduleWeekView(
                model: model,
                pdfMode: true,
                pdfDaysContentWidth: daysContentWidth
            )
        }
        .padding(self.pageMargin)
        .frame(width: self.a4LandscapeSize.width, height: self.a4LandscapeSize.height)
        .environment(\.colorScheme, .light) // always print PDFs in light mode

        let imageRenderer = ImageRenderer(content: view)
        imageRenderer.proposedSize = ProposedViewSize(self.a4LandscapeSize)
        imageRenderer.scale = 2.0 // 144 dpi – well printable, acceptable file size

        let appName = (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "")
        let pdfMetadata: [CFString: Any] = [
            kCGPDFContextTitle: title as CFString,
            kCGPDFContextCreator: appName as CFString,
            kCGPDFContextAuthor: appName as CFString
        ]

        // Document-level media box pinned to A4 landscape. Earlier
        // this was `nil`, which let Core Graphics fall back to its
        // default (US-Letter portrait) for any consumer that read
        // the document size before the first `beginPDFPage` –
        // including some print preview paths that locked orientation
        // from the document default and ignored the per-page override.
        // Setting both levels explicitly removes the ambiguity.
        var docMediaBox = CGRect(origin: .zero, size: a4LandscapeSize)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData),
              let pdfContext = CGContext(
                  consumer: consumer,
                  mediaBox: &docMediaBox,
                  pdfMetadata as CFDictionary
              )
        else {
            return Data()
        }

        var pageMediaBox = CGRect(origin: .zero, size: a4LandscapeSize)
        let pageInfo: [CFString: Any] = [kCGPDFContextMediaBox: NSData(
            bytes: &pageMediaBox, length: MemoryLayout<CGRect>.size
        )]
        pdfContext.beginPDFPage(pageInfo as CFDictionary)

        // `ImageRenderer.render(rasterizationScale:renderer:)` sets
        // the Y orientation **itself** correctly – the caller must
        // not flip the matrix again. The pattern matches the
        // ``DSGVOPDFRenderer`` 1:1.
        imageRenderer.render { _, drawAction in
            drawAction(pdfContext)
        }

        pdfContext.endPDFPage()
        pdfContext.closePDF()
        return pdfData as Data
    }

    /// Suggested file name for the share-sheet export, e.g.
    /// "Stundenplan-SoSe-2026.pdf".
    static func suggestedFilename(semesterName: String?) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let slug = (semesterName ?? "")
            .components(separatedBy: allowed.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        return slug.isEmpty ? "Stundenplan.pdf" : "Stundenplan-\(slug).pdf"
    }
}
