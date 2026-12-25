//
//  DSGVOExportFileWriter.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Turns an export bundle into a temporary file for the share sheet.
//  PDF pages are SwiftUI views and must be drawn on the main actor, so the
//  renderer yields between pages and reports progress; JSON encoding and
//  the file write run off the main actor.
//

import Foundation
import StudIpCore

enum DSGVOExportFileWriter {
    /// Writes `bundle` in `format` to the temporary directory and returns the
    /// file URL. `onProgress` receives values in `0...1` while PDF pages render.
    /// Nothing is written once the session `epoch` belongs to has ended: the
    /// sign-out has already emptied the directory by then.
    static func makeFile(
        bundle: ExportBundle,
        format: ExportFormat,
        orgId: String,
        epoch: SessionEpoch.Token,
        onProgress: @escaping (Double) -> Void
    ) async throws -> URL {
        let filename = DSGVODataExporter.suggestedFilename(forOrgId: orgId, format: format)
        switch format {
        case .pdf:
            let data = await DSGVOPDFRenderer().renderPDF(bundle: bundle, onProgress: onProgress)
            return try await self.write(data, filename: filename, epoch: epoch)
        case .json:
            return try await self.encodeAndWrite(bundle, filename: filename, epoch: epoch)
        }
    }

    @concurrent
    private nonisolated static func encodeAndWrite(
        _ bundle: ExportBundle,
        filename: String,
        epoch: SessionEpoch.Token
    ) async throws -> URL {
        let data = try DSGVODataExporter.encodeJSON(bundle: bundle)
        return try self.writeSync(data, filename: filename, epoch: epoch)
    }

    @concurrent
    private nonisolated static func write(
        _ data: Data,
        filename: String,
        epoch: SessionEpoch.Token
    ) async throws -> URL {
        try self.writeSync(data, filename: filename, epoch: epoch)
    }

    private nonisolated static func writeSync(
        _ data: Data,
        filename: String,
        epoch: SessionEpoch.Token
    ) throws -> URL {
        try SessionEpoch.shared.check(epoch)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(filename, isDirectory: false)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
