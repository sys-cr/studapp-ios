//
//  QuickLookPreview.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  `QLPreviewController` as a SwiftUI bridge.
//
//  ## Notes on the previewer setup
//
//  - **Display title:** `previewItemTitle` hook via the
//    `TitledPreviewItem` adapter so the `<id>__<name>` cache path does
//    not surface as a filename in the toolbar.
//  - **`UINavigationController` wrap:** `QLPreviewController` is
//    wrapped in a `UINavigationController` so the system toolbar
//    (Done / Share) appears and the standalone render mode (instead
//    of the embedded cover card) is enabled.
//  - **Cache path scheme:** `FileDownloadService` uses
//    `<orgId>/<id>/<name>` instead of an `<id>__<name>` prefix so
//    `getxattr` does not fail with EINVAL.
//  - **Auth header + HTML trap:** `Authorization: Bearer …` is set on
//    the download request, with a defense-in-depth validation of the
//    first 256 bytes.
//  - **OAuth2 content route:** URL from `<base>/file-refs/{id}/content`
//    instead of `meta.download-url` (the latter was `/sendfile.php`,
//    no OAuth2).
//  - **No trampoline VC:** presenting `QLPreviewController` modally
//    from a trampoline VC in `viewDidAppear` causes a SwiftUI-sheet /
//    UIKit-modal race that resurrects the sheet after dismiss. The
//    direct wrap via `UIViewControllerRepresentable` has no second
//    modal stage, so a re-render does not trigger another `present`.
//
//  Done hook:
//  `QLPreviewControllerDelegate.previewControllerDidDismiss` fires the
//  `onDismiss` closure (the caller sets its sheet item to `nil`).
//

#if canImport(QuickLook) && canImport(UIKit)
    import QuickLook
    import SwiftUI
    import UIKit

    /// SwiftUI wrapper around `QLPreviewController`.
    ///
    /// Use inside `.sheet(item:)`. The caller passes an `onDismiss`
    /// closure that sets the sheet item to `nil` when the user taps Done.
    public struct QuickLookPreview: UIViewControllerRepresentable {
        private let url: URL
        private let displayName: String?
        private let onDismiss: (() -> Void)?

        /// - Parameters:
        ///   - url: Local file URL (typically from
        ///     `FileDownloadService/download(_:jsonApiBaseUrl:)`).
        ///   - displayName: Optional. Shown as the title in the
        ///     QuickLook navigation bar (hides the internal
        ///     `<id>/<name>` cache convention).
        ///   - onDismiss: Optional. Fires when the user taps the Done
        ///     button. Caller convention: set the outer sheet item to
        ///     `nil`.
        public init(
            url: URL,
            displayName: String? = nil,
            onDismiss: (() -> Void)? = nil
        ) {
            self.url = url
            self.displayName = displayName
            self.onDismiss = onDismiss
        }

        /// Creates a QuickLook controller wrapped in a navigation controller.
        public func makeUIViewController(context: Context) -> UINavigationController {
            let qlc = QLPreviewController()
            qlc.dataSource = context.coordinator
            qlc.delegate = context.coordinator
            let nav = UINavigationController(rootViewController: qlc)
            nav.navigationBar.prefersLargeTitles = false
            return nav
        }

        /// Reloads the preview when the URL or display name changed and refreshes the dismiss handler.
        public func updateUIViewController(
            _ uiViewController: UINavigationController,
            context: Context
        ) {
            if context.coordinator.url != self.url
                || context.coordinator.displayName != self.displayName {
                context.coordinator.url = self.url
                context.coordinator.displayName = self.displayName
                (uiViewController.viewControllers.first as? QLPreviewController)?.reloadData()
            }
            // Update `onDismiss` on every update – a closure capture with
            // a stale `previewItem` binding would otherwise never close
            // the sheet.
            context.coordinator.onDismiss = self.onDismiss
        }

        /// Creates the coordinator acting as QuickLook data source and delegate.
        public func makeCoordinator() -> Coordinator {
            Coordinator(url: self.url, displayName: self.displayName, onDismiss: self.onDismiss)
        }

        /// Data source and delegate providing the single preview item.
        public final class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
            var url: URL
            var displayName: String?
            var onDismiss: (() -> Void)?

            init(url: URL, displayName: String?, onDismiss: (() -> Void)?) {
                self.url = url
                self.displayName = displayName
                self.onDismiss = onDismiss
            }

            /// Always one item.
            public func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
                1
            }

            /// Returns the file URL, titled with the display name when one is set.
            public func previewController(
                _ controller: QLPreviewController,
                previewItemAt index: Int
            ) -> QLPreviewItem {
                if let displayName {
                    return TitledPreviewItem(url: self.url, title: displayName)
                }
                return self.url as QLPreviewItem
            }

            /// Forwards the Done tap to the dismiss handler.
            public func previewControllerDidDismiss(_ controller: QLPreviewController) {
                // User tapped Done – close the sheet too.
                self.onDismiss?()
            }
        }
    }

    /// `QLPreviewItem` adapter that carries a display title in addition
    /// to the URL. Used to hide the internal `<id>/<name>` cache path
    /// convention from the user.
    private final class TitledPreviewItem: NSObject, QLPreviewItem {
        let previewItemURL: URL?
        let previewItemTitle: String?

        init(url: URL, title: String) {
            self.previewItemURL = url
            self.previewItemTitle = title
            super.init()
        }
    }
#endif
