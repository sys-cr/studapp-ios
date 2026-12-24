//
//  SchedulePrintService.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Print job directly from the app.
//
//  Stack:
//    - `UIPrintInteractionController` (UIKit bridge – one of the
//      system-API islands that SwiftUI does not offer directly).
//    - Source: PDF bytes from ``SchedulePDFRenderer``. UIKit shows
//      the system print dialog (AirPrint, locally available
//      printers) including preview and page selection.
//

import StudIpUI
import UIKit

enum SchedulePrintService {
    /// Presents the print dialog with the given PDF.
    ///
    /// - Parameters:
    ///   - pdfData: complete PDF data (e.g. from
    ///     ``SchedulePDFRenderer/renderWeekPDF(model:title:)``).
    ///   - jobName: name of the print job in the iOS printer queue.
    ///   - completion: invoked after print confirmation or cancel
    ///     (`true` = the user actually printed; `false` = cancelled
    ///     or not printable).
    @MainActor
    static func presentPrint(
        pdfData: Data,
        jobName: String,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard UIPrintInteractionController.isPrintingAvailable else {
            completion?(false)
            return
        }

        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.outputType = .general // treat the PDF as a document print
        info.jobName = jobName
        info.orientation = .landscape // matches A4 landscape from the renderer
        controller.printInfo = info
        controller.printingItem = pdfData
        controller.showsNumberOfCopies = true
        controller.showsPaperSelectionForLoadedPapers = true

        let onFinish: UIPrintInteractionController.CompletionHandler = { _, didPrint, _ in
            completion?(didPrint)
        }
        let isPresented: Bool
        if UIDevice.current.userInterfaceIdiom == .pad {
            // On iPad the dialog is a popover and needs an anchor: the top
            // trailing corner, where the tab's action menu sits.
            guard let window = self.keyWindow else {
                completion?(false)
                return
            }
            isPresented = controller.present(
                from: self.menuAnchor(in: window),
                in: window,
                animated: true,
                completionHandler: onFinish
            )
        } else {
            isPresented = controller.present(animated: true, completionHandler: onFinish)
        }
        if isPresented == false { completion?(false) }
    }

    /// Window of the scene the person is using.
    @MainActor
    private static var keyWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return active?.keyWindow
    }

    @MainActor
    private static func menuAnchor(in window: UIWindow) -> CGRect {
        let size = HitTarget.minimum
        let area = window.bounds.inset(by: window.safeAreaInsets)
        let isRightToLeft = window.effectiveUserInterfaceLayoutDirection == .rightToLeft
        return CGRect(
            x: isRightToLeft ? area.minX : area.maxX - size,
            y: area.minY,
            width: size,
            height: size
        )
    }
}
