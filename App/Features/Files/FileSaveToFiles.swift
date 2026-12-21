//
//  FileSaveToFiles.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  "In Dateien sichern": keeps a copy of a Stud.IP file outside the app.
//
//  The app's own download is a cache that is trimmed and wiped on sign-out,
//  so a file the user wants to keep has to leave it. Android saves into the
//  public Downloads folder; the iOS counterpart is the system export sheet,
//  where the user picks a place in the Files app (on the iPhone, in iCloud
//  Drive or with any file provider). The copy is taken from the local file
//  `FileDownloadService` already fetched for the preview.
//
//  Two ways in, both through `FilePreviewResolver`:
//   - the bar below the preview of an opened file, and
//   - the context menu of a file row, which loads the file in the preview
//     sheet and opens the export as soon as it is there.
//

import StudIpCore
import StudIpUI
import SwiftUI
import UIKit

/// Saves a file to the Files app, like `OpenURLAction` for links.
struct SaveFileToFilesAction {
    let handler: @MainActor (FileRef) -> Void

    @MainActor
    func callAsFunction(_ fileRef: FileRef) {
        self.handler(fileRef)
    }
}

extension EnvironmentValues {
    /// Set by `filePreviewPresentation`, so a file row offers the action
    /// only where a preview can run it.
    @Entry var saveFileToFiles: SaveFileToFilesAction?
}

extension View {
    /// Adds "In Dateien sichern" to the context menu of a file row.
    func fileSaveContextMenu(_ fileRef: FileRef) -> some View {
        self.modifier(FileSaveContextMenu(fileRef: fileRef))
    }
}

/// Context menu of a file row with the save action.
private struct FileSaveContextMenu: ViewModifier {
    let fileRef: FileRef

    @Environment(\.saveFileToFiles) private var saveFileToFiles

    func body(content: Content) -> some View {
        if let saveFileToFiles, self.fileRef.isDownloadable {
            content.contextMenu {
                Button {
                    saveFileToFiles(self.fileRef)
                } label: {
                    Label("feat.files.save_to_files", systemImage: "square.and.arrow.down")
                }
            }
        } else {
            content
        }
    }
}

/// Bar below the file preview with the save action, and its confirmation
/// once a copy was saved.
struct FileSaveBar: View {
    let isSaved: Bool
    let onSave: () -> Void

    var body: some View {
        Button(action: self.onSave) {
            Label(
                self.isSaved ? "feat.files.save_to_files.done" : "feat.files.save_to_files",
                systemImage: self.isSaved ? "checkmark.circle" : "square.and.arrow.down"
            )
            .font(StudAppFont.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
        }
        .buttonStyle(.bordered)
        .tint(StudAppColor.brand)
        .accessibilityHint(Text("feat.files.save_to_files.a11y_hint"))
        .accessibilityIdentifier("files.preview.save_to_files")
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity)
        .studAppMaterialBackground(.regular)
    }
}

/// The system export sheet for one local file. It copies the file, so the
/// app's cached copy stays where it is.
struct DocumentExportPicker: UIViewControllerRepresentable {
    let url: URL
    /// `true` once the copy was saved, `false` when the user cancelled.
    let onFinish: (Bool) -> Void

    static func makePicker(for url: URL) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.shouldShowFileExtensions = true
        return picker
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = Self.makePicker(for: self.url)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
        context.coordinator.onFinish = self.onFinish
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: self.onFinish)
    }

    /// Reports the outcome of the export.
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var onFinish: (Bool) -> Void

        init(onFinish: @escaping (Bool) -> Void) {
            self.onFinish = onFinish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            self.onFinish(urls.isEmpty == false)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            self.onFinish(false)
        }
    }
}
