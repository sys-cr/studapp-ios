//
//  FileShareSheet.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared wrapper around the iOS system share sheet for local file
//  exports, e.g. ``SettingsView`` (DSGVO export) and ``ScheduleScene``
//  (schedule PDF).
//
//  Background: a raw file `URL` makes the OS log show continuous
//  Sharing subsystem errors during schedule PDF export:
//
//    com.apple.ShareSheet  Error
//    Only support loading options for CKShare and SWY types.
//    error fetching item for URL:file:///…/tmp/Schedule-….pdf : (null)
//    error fetching file provider domain for URL:file:///…/tmp/…
//
//  Cause: when the `UIActivityViewController` receives the `URL` as a
//  raw `activityItems` element, iOS automatically attempts a few
//  metadata lookups (guess `UTType`, resolve a FileProvider domain
//  for the "Save to Files" action, generate a preview). For a file
//  in the app `tmp` sandbox there is **no** FileProvider – every
//  lookup logs an error. Functionally harmless, but the OS log gets
//  spammed and the Sharing subsystem telemetry reports phantom
//  errors.
//
//  Fix: ``PDFActivityItemSource`` as a ``UIActivityItemSource``
//  explicitly hands the system:
//
//    - `placeholderItem(...)`            → the `URL` itself (type hint)
//    - `itemForActivityType(...)`        → the `URL` (actual content)
//    - `dataTypeIdentifierForActivityType(...)` → `UTType.pdf.identifier`
//    - `subjectForActivityType(...)`     → subject (mail / AirDrop)
//
//  This removes the speculative metadata lookups; the share sheet
//  knows immediately: PDF, subject is X, file lives at this URL.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// SwiftUI `UIViewControllerRepresentable` around a system
/// `UIActivityViewController` for **a single local file** (typically
/// a PDF in the app `tmp` area).
///
/// `subject` appears in the mail compose sheet as the subject line and
/// in the AirDrop recipient view as the document title. `nil` lets iOS
/// derive a fallback from the filename.
struct FileShareSheet: UIViewControllerRepresentable {
    let url: URL
    let subject: String?
    let utType: UTType
    /// Runs when the file was handed over, not when the sheet was closed
    /// without choosing anything.
    let onShared: (() -> Void)?

    init(url: URL, subject: String? = nil, utType: UTType = .pdf, onShared: (() -> Void)? = nil) {
        self.url = url
        self.subject = subject
        self.utType = utType
        self.onShared = onShared
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let source = FileActivityItemSource(
            url: url,
            subject: subject,
            utType: utType
        )
        let controller = UIActivityViewController(
            activityItems: [source],
            applicationActivities: nil
        )
        controller.completionWithItemsHandler = { [onShared] _, completed, _, _ in
            if completed { onShared?() }
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // Items + source are set in make – no update needed.
    }
}

// MARK: - Exports

extension View {
    /// A share sheet for a file from ``TemporaryExport``, which is removed
    /// once the sheet is closed.
    func exportShareSheet<Item: Identifiable & Equatable>(
        item: Binding<Item?>,
        url: KeyPath<Item, URL>,
        @ViewBuilder content: @escaping (Item) -> some View
    ) -> some View {
        self.modifier(ExportShareSheet(item: item, url: url, sheet: content))
    }
}

private struct ExportShareSheet<Item: Identifiable & Equatable, Sheet: View>: ViewModifier {
    @Binding var item: Item?
    let url: KeyPath<Item, URL>
    @ViewBuilder let sheet: (Item) -> Sheet
    /// `item` is gone by the time the sheet has closed.
    @State private var shared: URL?

    func body(content: Content) -> some View {
        content
            .onChange(of: self.item) { _, item in
                if let item { self.shared = item[keyPath: self.url] }
            }
            .sheet(item: self.$item, onDismiss: self.removeFile, content: self.sheet)
    }

    private func removeFile() {
        guard let shared else { return }
        self.shared = nil
        TemporaryExport.remove(shared)
    }
}

// MARK: - UIActivityItemSource

/// Explicitly hands the `UIActivityViewController` the UTType + subject
/// so iOS does no speculative metadata lookups (FileProvider domain,
/// type sniffing) on the tmp file (see file header). `NSObject`
/// subclass because `UIActivityItemSource` is an Objective-C protocol.
private final class FileActivityItemSource: NSObject, UIActivityItemSource {
    let url: URL
    let subject: String?
    let utType: UTType

    init(url: URL, subject: String?, utType: UTType) {
        self.url = url
        self.subject = subject
        self.utType = utType
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        // The placeholder must be of the same *type* as the real item –
        // otherwise iOS-internal eligibility filters (e.g. "only hand
        // to Mail when Item == URL / Data / String") will not apply.
        // We return the final URL as the placeholder directly; this is
        // deliberately the same object as the real item.
        self.url
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        self.url
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        dataTypeIdentifierForActivityType activityType: UIActivity.ActivityType?
    ) -> String {
        // Hand back the UTI explicitly – this disables the system-internal
        // type-sniffing lookups, which otherwise log an error when they
        // receive no answer.
        self.utType.identifier
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        subjectForActivityType activityType: UIActivity.ActivityType?
    ) -> String {
        self.subject ?? self.url.deletingPathExtension().lastPathComponent
    }
}
