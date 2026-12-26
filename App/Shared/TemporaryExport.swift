//
//  TemporaryExport.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The one place that writes files for the share sheet. They hold personal
//  data (names, timetables, the data export), so they are unreadable while
//  the device is locked. Signing out empties the directory.
//

import Foundation

nonisolated enum TemporaryExport {
    static let directory = FileManager.default.temporaryDirectory
    static let writingOptions: Data.WritingOptions = [.atomic, .completeFileProtection]

    /// Writes `data` as `filename`, replacing an earlier export of that name.
    static func write(_ data: Data, filename: String, in directory: URL = Self.directory) throws -> URL {
        let url = directory.appendingPathComponent(filename, isDirectory: false)
        try data.write(to: url, options: self.writingOptions)
        return url
    }

    /// Removes an export once the share sheet is closed; whoever got it has
    /// a copy.
    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
