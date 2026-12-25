//
//  FileProviderContext.swift
//  StudIpPlatform / FileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The small, non-secret piece of session state the app hands to the File
//  Provider extension through the shared app group: which organisation is
//  signed in and where its JSON:API lives.
//  Tokens never go here – they stay in the shared Keychain group.
//

import FileProvider
import Foundation

/// What the File Provider extension needs to build a JSON:API client.
public struct FileProviderContext: Codable, Equatable, Sendable {
    /// The signed-in organisation; also selects the Keychain token item.
    public let orgId: String
    /// The organisation's JSON:API base URL, including `/jsonapi.php/v1/`.
    public let jsonApiBaseURL: URL

    /// Returns `nil` unless the organisation is set and the base URL is HTTPS.
    public init?(orgId: String, jsonApiBaseURL: URL) {
        guard orgId.isEmpty == false, jsonApiBaseURL.scheme?.lowercased() == "https",
              jsonApiBaseURL.host?.isEmpty == false
        else { return nil }
        self.orgId = orgId
        self.jsonApiBaseURL = jsonApiBaseURL
    }
}

/// Reads and writes the ``FileProviderContext`` and the access flag in the
/// shared app-group defaults. The app writes, the extension reads.
public struct FileProviderContextStore: @unchecked Sendable {
    /// The app group shared by the app and the extension. Read from the
    /// `StudAppAppGroup` key of the running target, so a build under another
    /// team can use a group of its own.
    public static let appGroup = Bundle.main.object(forInfoDictionaryKey: "StudAppAppGroup") as? String
        ?? "group.de.studapp2.open"

    private static let contextKey = "fileprovider.context"

    private let defaults: UserDefaults

    /// A store over the given defaults (tests pass their own suite).
    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// The store in the shared app group; `nil` when the group is not
    /// provisioned for this process.
    public static func shared() -> FileProviderContextStore? {
        UserDefaults(suiteName: self.appGroup).map(FileProviderContextStore.init(defaults:))
    }

    /// Saves the context of the session that was just established.
    public func save(_ context: FileProviderContext) {
        guard let data = try? JSONEncoder().encode(context) else { return }
        self.defaults.set(data, forKey: Self.contextKey)
    }

    /// The stored context, re-validated – decoding bypasses the initializer,
    /// so a stored value that no longer passes its checks is treated as absent.
    public func load() -> FileProviderContext? {
        guard let data = self.defaults.data(forKey: Self.contextKey),
              let decoded = try? JSONDecoder().decode(FileProviderContext.self, from: data)
        else { return nil }
        return FileProviderContext(orgId: decoded.orgId, jsonApiBaseURL: decoded.jsonApiBaseURL)
    }

    /// Removes the context (sign-out, local data erasure).
    public func clear() {
        self.defaults.removeObject(forKey: Self.contextKey)
    }
}

/// The one File Provider domain the app registers.
public enum FileProviderDomainIdentity {
    /// Stable domain identifier; not shown to the user.
    public static let identifier = NSFileProviderDomainIdentifier("de.studapp2.open.files")
}
