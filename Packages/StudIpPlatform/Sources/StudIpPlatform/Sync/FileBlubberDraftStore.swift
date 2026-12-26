//
//  FileBlubberDraftStore.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The unfinished private chat of each organisation, one small file each: a
//  short text and the people it is for. Like the database next to it, it
//  stays out of backups and is encrypted until the first unlock. Sign-out
//  removes the whole directory (`DeviceTraces`).
//

import Foundation
import OSLog
import StudIpCore

/// ``BlubberDraftStore`` in protected files.
///
/// `@unchecked Sendable`: immutable apart from the file system.
public final class FileBlubberDraftStore: BlubberDraftStore, @unchecked Sendable {
    private static let logger = Logger(subsystem: "de.studapp2.open", category: "blubber.draft")

    /// Where the files are, in the app's own Application Support directory.
    public static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "UnfinishedChats", directoryHint: .isDirectory)
    }

    private let directory: URL

    /// Creates the store in `directory`.
    public init(directory: URL = FileBlubberDraftStore.defaultDirectory) {
        self.directory = directory
    }

    /// A draft this version cannot read any more counts as none.
    public func load(forOrgId orgId: String) -> BlubberPrivateChatDraft? {
        guard let data = try? Data(contentsOf: self.file(forOrgId: orgId)) else { return nil }
        return try? JSONDecoder().decode(BlubberPrivateChatDraft.self, from: data)
    }

    /// Replaces the unfinished chat; `nil` removes the file.
    public func save(_ draft: BlubberPrivateChatDraft?, forOrgId orgId: String) throws {
        let file = self.file(forOrgId: orgId)
        guard let draft else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        do {
            try self.prepareDirectory()
            try JSONEncoder().encode(draft).write(to: file, options: Self.writingOptions)
        } catch {
            Self.logger.error("Unfinished chat not stored: \(error.localizedDescription, privacy: .private)")
            throw error
        }
    }

    /// Removes the unfinished chats of every organisation.
    public func removeAll() {
        try? FileManager.default.removeItem(at: self.directory)
    }

    private static var writingOptions: Data.WritingOptions {
        #if os(iOS)
            [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
            .atomic
        #endif
    }

    /// The backup exclusion of the directory covers the files in it, also
    /// after an atomic write replaced one.
    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        var directory = self.directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }

    /// The org id can contain a path, so every other character is escaped.
    private func file(forOrgId orgId: String) -> URL {
        let name = orgId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "org"
        return self.directory.appendingPathComponent(name + ".json", isDirectory: false)
    }
}
