//
//  UploadDocumentPicker.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  UIKit bridge to the system document picker.
//
//  Pure SwiftUI rule: UIKit islands are only allowed for
//  `QLPreviewController` and `FileProviderUIExtension` – this is a
//  **third, narrowly scoped island** because
//  `UIDocumentPickerViewController` has no pure-SwiftUI replacement
//  (Apple's `.fileImporter` modifier still has too many
//  limitations on iOS 17 – no multi-file selection control, no
//  `asCopy:false` mode, weaker VoiceOver operability). Once Apple
//  closes that gap, this file can go away.
//
//  Responsibility: open the system picker, deliver the selected
//  file URL, resolve the MIME type via the file extension.
//  Validation (server authority, MIME allowlist, filesize limit)
//  lives in ``FileUploadService``.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// SwiftUI wrapper around `UIDocumentPickerViewController` for the
/// upload flow.
struct UploadDocumentPicker: UIViewControllerRepresentable {
    /// Returns the selected file, or `nil` on cancel. The caller
    /// additionally receives the resolved MIME type (heuristically
    /// from the file extension via `UTType/preferredMIMEType`).
    let onPicked: (_ fileURL: URL, _ mimeType: String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: self.onPicked)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // `.item` is a catch-all – the service allowlist handles
        // the actual filter logic. The user sees the same Files-app
        // content as for any other system share.
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.item],
            asCopy: true // we receive a sandbox-private copy
        )
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {
        // Stateless – no update logic needed.
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPicked: (URL, String) -> Void

        init(onPicked: @escaping (URL, String) -> Void) {
            self.onPicked = onPicked
        }

        func documentPicker(
            _ controller: UIDocumentPickerViewController,
            didPickDocumentsAt urls: [URL]
        ) {
            guard let url = urls.first else { return }
            self.onPicked(url, Self.mimeType(for: url))
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            // Cancel: no callback – the view model stays in its previous state.
        }

        /// MIME lookup via the file extension. Falls back to
        /// `application/octet-stream`, which the service allowlist
        /// then rejects (producing a clear error message instead of
        /// a cryptic server 422).
        private static func mimeType(for url: URL) -> String {
            let ext = url.pathExtension
            guard ext.isEmpty == false,
                  let type = UTType(filenameExtension: ext),
                  let mime = type.preferredMIMEType
            else {
                return "application/octet-stream"
            }
            return mime
        }
    }
}
