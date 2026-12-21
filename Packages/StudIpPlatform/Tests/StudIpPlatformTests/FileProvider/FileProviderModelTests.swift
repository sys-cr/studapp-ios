//
//  FileProviderModelTests.swift
//  StudIpPlatformTests / FileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Identifiers, the shared context, item mapping, paging, sync anchors,
//  token gate and error mapping of the Files-app integration.
//

import FileProvider
@testable import StudIpCore
@testable import StudIpPlatform
import UniformTypeIdentifiers
import XCTest

final class FileProviderNodeTests: XCTestCase {
    func test_identifiersRoundTrip() {
        let nodes: [FileProviderNode] = [.root, .workingSet, .course("c1"), .folder("f_2"), .file("a-3")]
        for node in nodes {
            XCTAssertEqual(FileProviderNode(node.identifier), node)
        }
    }

    func test_rootAndWorkingSetUseTheSystemIdentifiers() {
        XCTAssertEqual(FileProviderNode.root.identifier, .rootContainer)
        XCTAssertEqual(FileProviderNode.workingSet.identifier, .workingSet)
    }

    func test_identifierCarriesOnlyKindAndServerId() {
        XCTAssertEqual(FileProviderNode.file("abc123").identifier.rawValue, "file:abc123")
    }

    func test_rejectsIdsThatCouldEscapeTheRoutePath() {
        let hostile = ["file:../users/me", "folder:a/b", "course:", "file:a?x=1", "unknown:abc", "file:%2e%2e"]
        for raw in hostile {
            XCTAssertNil(FileProviderNode(NSFileProviderItemIdentifier(raw)), raw)
        }
    }

    func test_rejectsOverlongIds() {
        let raw = "file:" + String(repeating: "a", count: 65)
        XCTAssertNil(FileProviderNode(NSFileProviderItemIdentifier(raw)))
    }
}

final class FileProviderContextStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        self.suiteName = "fileprovider-tests-\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        super.tearDown()
    }

    private func makeContext() -> FileProviderContext {
        FileProviderContext(orgId: "org", jsonApiBaseURL: URL(string: "https://studip.example/jsonapi.php/v1/")!)!
    }

    func test_savedContextLoadsBack() {
        let store = FileProviderContextStore(defaults: self.defaults)
        store.save(self.makeContext())
        XCTAssertEqual(store.load(), self.makeContext())
    }

    func test_clearRemovesContext() {
        let store = FileProviderContextStore(defaults: self.defaults)
        store.save(self.makeContext())
        store.clear()
        XCTAssertNil(store.load())
    }

    func test_contextRequiresHttpsAndAnOrg() throws {
        XCTAssertNil(try FileProviderContext(
            orgId: "org",
            jsonApiBaseURL: XCTUnwrap(URL(string: "http://studip.example/"))
        ))
        XCTAssertNil(try FileProviderContext(
            orgId: "",
            jsonApiBaseURL: XCTUnwrap(URL(string: "https://studip.example/"))
        ))
    }

    func test_tamperedStoredContextIsIgnored() {
        let raw = #"{"orgId":"org","jsonApiBaseURL":"http://evil.example/"}"#
        self.defaults.set(Data(raw.utf8), forKey: "fileprovider.context")
        XCTAssertNil(FileProviderContextStore(defaults: self.defaults).load())
    }
}

final class FileProviderItemTests: XCTestCase {
    private let mk = Date(timeIntervalSince1970: 1_700_000_000)
    private let ch = Date(timeIntervalSince1970: 1_700_100_000)

    func test_courseIsAReadOnlyFolderBelowTheRoot() {
        let item = FileProviderItem.course(CourseResource(id: "c1", title: "Vorlesung: INF.1 Logik"))
        XCTAssertEqual(item.itemIdentifier, FileProviderNode.course("c1").identifier)
        XCTAssertEqual(item.parentItemIdentifier, .rootContainer)
        XCTAssertEqual(item.filename, "Vorlesung: Logik")
        XCTAssertEqual(item.contentType, .folder)
        XCTAssertEqual(item.capabilities, [.allowsReading, .allowsContentEnumerating])
    }

    func test_folderNameIsSanitized() {
        let folder = FolderResource(id: "f1", folderType: "StandardFolder", name: "../Skripte/", mkdate: mk, chdate: ch)
        let item = FileProviderItem.folder(folder, parent: .course("c1"))
        XCTAssertEqual(item.filename, "__Skripte_")
        XCTAssertEqual(item.parentItemIdentifier, FileProviderNode.course("c1").identifier)
    }

    func test_fileMapsSizeTypeDatesAndIsReadOnly() {
        let file = FileRefResource(
            id: "r1", name: "Blatt 1.pdf", filesize: 2_048, mimeType: "application/pdf", mkdate: mk, chdate: ch
        )
        let item = FileProviderItem.file(file, parent: .folder("f1"))
        XCTAssertEqual(item.contentType, .pdf)
        XCTAssertEqual(item.documentSize, 2_048)
        XCTAssertEqual(item.creationDate, self.mk)
        XCTAssertEqual(item.contentModificationDate, self.ch)
        XCTAssertEqual(item.capabilities, [.allowsReading])
    }

    func test_unknownMimeFallsBackToTheExtension() {
        let file = FileRefResource(
            id: "r1",
            name: "notes.txt",
            mimeType: "application/x-unknown-thing",
            mkdate: mk,
            chdate: ch
        )
        XCTAssertEqual(FileProviderItem.file(file, parent: .folder("f1")).contentType, .plainText)
    }

    func test_contentVersionFollowsTheServerChangeDate() {
        let old = FileRefResource(id: "r1", name: "a.pdf", filesize: 1, mkdate: mk, chdate: ch)
        let new = FileRefResource(id: "r1", name: "a.pdf", filesize: 1, mkdate: mk, chdate: ch.addingTimeInterval(60))
        let oldVersion = FileProviderItem.file(old, parent: .folder("f")).itemVersion
        let newVersion = FileProviderItem.file(new, parent: .folder("f")).itemVersion
        XCTAssertNotEqual(oldVersion.contentVersion, newVersion.contentVersion)
        XCTAssertEqual(
            oldVersion.contentVersion,
            FileProviderItem.file(old, parent: .folder("f")).itemVersion.contentVersion
        )
    }
}

final class FileProviderPagingTests: XCTestCase {
    func test_firstPageStartsAtZeroForTheSystemInitialPages() {
        let items = Array(0 ..< 5)
        let sortedByName = NSFileProviderPage.initialPageSortedByName as Data
        let page = FileProviderPaging.page(items, startingAt: sortedByName, size: 2)
        XCTAssertEqual(page.items, [0, 1])
        XCTAssertNotNil(page.next)
    }

    func test_followingPagesContinueUntilTheEnd() throws {
        let items = Array(0 ..< 5)
        let first = FileProviderPaging.page(items, startingAt: Data(), size: 2)
        let second = try FileProviderPaging.page(items, startingAt: XCTUnwrap(first.next), size: 2)
        let third = try FileProviderPaging.page(items, startingAt: XCTUnwrap(second.next), size: 2)
        XCTAssertEqual(second.items, [2, 3])
        XCTAssertEqual(third.items, [4])
        XCTAssertNil(third.next)
    }

    func test_outOfRangePageIsEmpty() {
        let page = FileProviderPaging.page([1, 2], startingAt: Data("offset:9".utf8), size: 2)
        XCTAssertEqual(page.items, [])
        XCTAssertNil(page.next)
    }
}

final class FileProviderSyncAnchorTests: XCTestCase {
    func test_freshAnchorReportsNoChanges() {
        let now = Date(timeIntervalSince1970: 1_000)
        let anchor = FileProviderSyncAnchor.make(now: now)
        XCTAssertTrue(FileProviderSyncAnchor.isFresh(anchor, now: now.addingTimeInterval(30)))
    }

    func test_oldOrUnreadableAnchorExpires() {
        let now = Date(timeIntervalSince1970: 1_000)
        let anchor = FileProviderSyncAnchor.make(now: now)
        XCTAssertFalse(FileProviderSyncAnchor.isFresh(anchor, now: now.addingTimeInterval(600)))
        XCTAssertFalse(FileProviderSyncAnchor.isFresh(Data("garbage".utf8), now: now))
    }
}

final class FileProviderAccessTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func tokens(expiringIn seconds: TimeInterval) -> OAuth2Tokens {
        OAuth2Tokens(
            accessToken: "access",
            refreshToken: "refresh",
            expiresAt: self.now.addingTimeInterval(seconds),
            scope: []
        )
    }

    func test_validTokenIsHandedOut() throws {
        XCTAssertEqual(try FileProviderAccess.accessToken(from: self.tokens(expiringIn: 600), now: self.now), "access")
    }

    func test_missingOrExpiringTokenAsksForSignIn() {
        for tokens in [nil, self.tokens(expiringIn: -1), self.tokens(expiringIn: 5)] {
            XCTAssertThrowsError(try FileProviderAccess.accessToken(from: tokens, now: self.now)) { error in
                XCTAssertEqual((error as? NSFileProviderError)?.code, .notAuthenticated)
            }
        }
    }
}

final class FileProviderErrorMappingTests: XCTestCase {
    private func code(_ error: Error) -> NSFileProviderError.Code? {
        (FileProviderErrorMapping.map(error) as? NSFileProviderError)?.code
    }

    func test_statusCodesMapToFileProviderErrors() {
        XCTAssertEqual(self.code(JsonApiError(status: 401)), .notAuthenticated)
        XCTAssertEqual(self.code(JsonApiError(status: 403)), .noSuchItem)
        XCTAssertEqual(self.code(JsonApiError(status: 404)), .noSuchItem)
        XCTAssertEqual(self.code(JsonApiError(status: -1, code: "transport")), .serverUnreachable)
        XCTAssertEqual(self.code(JsonApiError(status: 503)), .serverUnreachable)
    }

    func test_fileProviderErrorsPassThrough() {
        XCTAssertEqual(self.code(NSFileProviderError(.notAuthenticated)), .notAuthenticated)
    }

    func test_cancellationBecomesUserCancelled() {
        let mapped = FileProviderErrorMapping.map(CancellationError()) as? CocoaError
        XCTAssertEqual(mapped?.code, .userCancelled)
    }
}

final class KeychainAccessGroupTests: XCTestCase {
    func test_queriesCarryTheSharedAccessGroup() {
        let query = KeychainTokenStorage.baseQuery(service: "svc", accessGroup: "TEAM.de.studapp2.open")
        XCTAssertEqual(query[kSecAttrAccessGroup as String] as? String, "TEAM.de.studapp2.open")
        XCTAssertEqual(query[kSecAttrService as String] as? String, "svc")
    }

    func test_queriesWithoutGroupUseTheDefaultGroup() {
        XCTAssertNil(KeychainTokenStorage.baseQuery(service: "svc", accessGroup: nil)[kSecAttrAccessGroup as String])
    }

    func test_unresolvedBuildSettingIsNoAccessGroup() {
        XCTAssertNil(KeychainTokenStorage.validatedAccessGroup("$(AppIdentifierPrefix)de.studapp2.open"))
        XCTAssertNil(KeychainTokenStorage.validatedAccessGroup(".de.studapp2.open"))
        XCTAssertNil(KeychainTokenStorage.validatedAccessGroup(nil))
        XCTAssertEqual(KeychainTokenStorage.validatedAccessGroup("AB12CD.de.studapp2.open"), "AB12CD.de.studapp2.open")
    }
}
