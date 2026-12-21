//
//  StorageInventoryGuardTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Scans the app, extension and package sources for storage APIs and fails
//  when a file uses one without being listed in `StorageInventory`. The
//  teardown test can only verify locations it knows about; this is what
//  makes a new one known. The simulator reads the sources from the host
//  file system, the same way the snapshot tests read their references.
//

@testable import StudApp
import XCTest

final class StorageInventoryGuardTests: XCTestCase {
    /// `studapp-ios/`, two levels above this file.
    private static let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    func test_everySourceUsingAStorageAPI_isInTheInventory() throws {
        let users = try self.storageAPIUsers()
        XCTAssertFalse(users.isEmpty, "the scan found nothing – wrong root?")
        let unlisted = users.keys.filter { StorageInventory.listedSources.contains($0) == false }.sorted()
        for path in unlisted {
            XCTFail(
                "\(path) uses \(users[path] ?? []) but is not in StorageInventory – "
                    + "add it to a location and, if it holds account data, clear and verify it at logout"
            )
        }
    }

    /// Keeps the inventory honest the other way round: a listed file that no
    /// longer exists or no longer persists anything is stale documentation.
    func test_everyListedSource_stillUsesAStorageAPI() throws {
        let users = try self.storageAPIUsers()
        for path in StorageInventory.listedSources.sorted() {
            XCTAssertNotNil(users[path], "\(path) is listed in StorageInventory but uses no storage API")
        }
    }

    /// The scanner must see a storage call in code and ignore one in a
    /// comment – otherwise the guard above could stay green by accident.
    func test_scanner_detectsCodeAndIgnoresComments() {
        let code = """
        // UserDefaults.standard.set(1, forKey: "commented")
        /// `temporaryDirectory` in a doc comment
        let url = FileManager.default.temporaryDirectory
        """
        XCTAssertEqual(Self.apis(in: code), ["temporaryDirectory"])
    }

    // MARK: - Scan

    /// Repository-relative path → storage APIs the file uses.
    private func storageAPIUsers() throws -> [String: [String]] {
        var users: [String: [String]] = [:]
        let fileManager = FileManager.default
        let rootPath = Self.repositoryRoot.standardizedFileURL.path + "/"
        for root in StorageInventory.scannedRoots {
            let directory = Self.repositoryRoot.appendingPathComponent(root, isDirectory: true)
            XCTAssertTrue(fileManager.fileExists(atPath: directory.path), "missing source root \(root)")
            let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: nil)
            while let url = enumerator?.nextObject() as? URL {
                guard url.pathExtension == "swift" else { continue }
                let text = try String(contentsOf: url, encoding: .utf8)
                let apis = Self.apis(in: text)
                guard apis.isEmpty == false else { continue }
                let relative = url.standardizedFileURL.path.replacingOccurrences(of: rootPath, with: "")
                users[relative] = apis
            }
        }
        return users
    }

    /// Storage APIs used on code lines of `text`, in inventory order.
    private static func apis(in text: String) -> [String] {
        let code = text.split(separator: "\n").filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("//") == false && trimmed.hasPrefix("*") == false
        }
        return StorageInventory.storageAPIs.filter { api in code.contains { $0.contains(api) } }
    }
}
