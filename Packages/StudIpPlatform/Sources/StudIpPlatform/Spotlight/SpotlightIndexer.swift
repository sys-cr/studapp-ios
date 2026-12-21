//
//  SpotlightIndexer.swift
//  StudIpPlatform / Spotlight
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  CoreSpotlight bridge for ``Course``, ``Announcement``, and
//  ``FileRef``. Sits behind a thin actor so the sync services can call
//  it from any context without worrying about CoreSpotlight's
//  thread-safety guarantees.
//
//  Constraints:
//   - **Privacy invariant**: index payloads never carry PII. Course
//     name + course number (yes), announcement headline (yes), file name + course
//     title (yes) – but **never** the lecturer's full name, the body of an
//     announcement, the file owner, or any internal Stud.IP IDs visible
//     to the user.
//   - **Top-100 per category** (`Maximum CSSearchableItem load`): the
//     indexer accepts at most 100 items per category. Callers are
//     expected to pre-sort by recency (`updatedAt` desc) so the most
//     relevant items survive the cap.
//   - **Deep-link domain**: the `uniqueIdentifier` doubles as the URL
//     path component – `course:<id>`, `announcement:<id>`,
//     `file:<id>` – so the App-side `onContinueUserActivity` handler
//     can route to the right screen without an extra lookup table.
//   - **Domain identifier**: every item carries
//     `domainIdentifier = "de.studapp2.open.<category>"` so the App can
//     wipe a single category via `deleteAllSearchableItems(...)` when
//     the user logs out / switches org.
//
//  Lifecycle:
//   - Each `index<Category>(...)` call replaces the category entries
//     (idempotent, last-write-wins). Use `deleteAll()` on logout /
//     org switch to clear the org-bound items.
//   - The actor logs errors as `os_log` (no PII – only counts +
//     category names).
//

import CoreSpotlight
import Foundation
import OSLog
import StudIpCore
import UniformTypeIdentifiers

/// Hard cap on the number of items the indexer accepts per category.
/// Aligns with Apple's "top-100 recently-relevant" recommendation for
/// `CSSearchableItem` indexing. Public for tests + view-model
/// pre-trimming.
public enum SpotlightCategory: String, CaseIterable, Sendable {
    case course
    case announcement
    case file

    /// Domain identifier prefix used in `CSSearchableItem.domainIdentifier`.
    /// `deleteSearchableItems(withDomainIdentifiers:)` matches on this
    /// string, so it must stay stable across builds.
    public var domainIdentifier: String {
        "de.studapp2.open.spotlight.\(self.rawValue)"
    }

    /// Schema-prefix used in the deep-link path. Matches what
    /// ``SpotlightDeepLink/parse(_:)`` expects.
    public var deepLinkPrefix: String {
        self.rawValue
    }
}

/// Parsed deep-link result. Returned by ``SpotlightDeepLink/parse(_:)``
/// for the App's `onContinueUserActivity` handler.
public struct SpotlightDeepLink: Hashable, Sendable {
    /// Content category the item belongs to.
    public let category: SpotlightCategory
    /// Identifier of the item within its category.
    public let id: String

    /// Creates a deep link to the item `id` in `category`.
    public init(category: SpotlightCategory, id: String) {
        self.category = category
        self.id = id
    }

    /// Parses an identifier of the form `course:<id>` /
    /// `announcement:<id>` / `file:<id>`. Returns `nil` on shape
    /// mismatch, unknown category or an id outside `isValidId(_:)`.
    public static func parse(_ identifier: String) -> SpotlightDeepLink? {
        guard let separator = identifier.firstIndex(of: ":") else { return nil }
        let categoryRaw = String(identifier[..<separator])
        let id = String(identifier[identifier.index(after: separator)...])
        guard
            let category = SpotlightCategory(rawValue: categoryRaw),
            Self.isValidId(id)
        else {
            return nil
        }
        return SpotlightDeepLink(category: category, id: id)
    }

    /// Longest id accepted; Stud.IP ids are 32-char hex or 36-char UUIDs.
    static let maxIdLength = 64

    /// Whether `id` looks like a Stud.IP id: 1–64 ASCII letters, digits,
    /// `-` or `_`. Rejects separators such as `/`, `?`, `%` or `.` so an
    /// id can never change the shape of an API path.
    static func isValidId(_ id: String) -> Bool {
        guard id.isEmpty == false, id.utf8.count <= self.maxIdLength else { return false }
        return id.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"),
                 UInt8(ascii: "A") ... UInt8(ascii: "Z"),
                 UInt8(ascii: "0") ... UInt8(ascii: "9"),
                 UInt8(ascii: "-"), UInt8(ascii: "_"):
                true
            default:
                false
            }
        }
    }

    /// Inverse of ``parse(_:)`` – produces the identifier used in
    /// `CSSearchableItem`.
    public var identifier: String {
        "\(self.category.deepLinkPrefix):\(self.id)"
    }
}

/// Actor wrapper around a `CSSearchableIndex`. iOS does not require
/// external serialization (CoreSpotlight is already thread-safe) but the
/// actor gives us a clean DI seam for tests.
public actor SpotlightIndexer {
    /// Hard cap on items per category. Apple recommends <= 100 for
    /// "recently-relevant" indexing – beyond that the system tends to
    /// drop entries silently.
    public static let maxItemsPerCategory = 100

    private let index: CSSearchableIndex
    /// Indexes that may still hold items written before the app moved to
    /// ``protectedIndex()``; clearing empties them too, indexing never
    /// writes to them.
    private let formerIndexes: [CSSearchableIndex]

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "platform.spotlight"
    )

    /// Creates an indexer writing to `index`.
    ///
    /// - Parameters:
    ///   - index: The index this indexer writes to.
    ///   - formerIndexes: Indexes an earlier version wrote to;
    ///     ``deleteAll(in:)`` clears them as well, so a sign-out also removes
    ///     what they still hold.
    public init(index: CSSearchableIndex = SpotlightIndexer.protectedIndex(), formerIndexes: [CSSearchableIndex] = []) {
        self.index = index
        self.formerIndexes = formerIndexes
    }

    /// Name of the app's own index.
    public static let indexName = "de.studapp2.open.spotlight"

    /// The app's index. On iOS its items are encrypted with the complete
    /// data-protection class – unreadable while the device is locked –
    /// instead of the system index's "until first unlock". An indexing
    /// attempt while locked fails and is logged; the next sign-in or cold
    /// start indexes again.
    public static func protectedIndex() -> CSSearchableIndex {
        #if os(iOS)
            CSSearchableIndex(name: self.indexName, protectionClass: .complete)
        #else
            CSSearchableIndex(name: self.indexName)
        #endif
    }

    // MARK: - Public indexing entry points

    /// Replaces the indexed courses with the supplied set (capped at
    /// 100). Idempotent – call after a successful sync to keep
    /// Spotlight in sync with the local cache.
    ///
    /// Course payload: title + course number (visible Stud.IP
    /// metadata; the lecturer's name is **not** included).
    public func indexCourses(_ courses: [Course]) async {
        let capped = courses.prefix(Self.maxItemsPerCategory)
        let items = capped.map { course in
            self.makeItem(
                identifier: SpotlightDeepLink(category: .course, id: course.id).identifier,
                title: course.displayTitle,
                contentDescription: course.number,
                category: .course
            )
        }
        await self.replace(items: items, in: .course)
    }

    /// Replaces the indexed announcements with the supplied set
    /// (capped at 100, expected pre-sorted by date desc).
    ///
    /// Payload: headline only. The full body is **not** indexed –
    /// Spotlight previews could leak the body across iCloud-synced
    /// devices.
    public func indexAnnouncements(_ announcements: [Announcement]) async {
        let capped = announcements.prefix(Self.maxItemsPerCategory)
        let items = capped.map { announcement in
            self.makeItem(
                identifier: SpotlightDeepLink(category: .announcement, id: announcement.id).identifier,
                title: announcement.topic,
                contentDescription: nil,
                category: .announcement
            )
        }
        await self.replace(items: items, in: .announcement)
    }

    /// Replaces the indexed file refs with the supplied set (capped
    /// at 100). Payload: filename + optional course / folder context.
    ///
    /// `contextProvider` resolves the file's `folderId` (or any other
    /// caller-chosen key) to a human-readable context string – we
    /// keep this in the caller's hands so the indexer stays
    /// platform-neutral with respect to the repository stack.
    public func indexFileRefs(
        _ files: [FileRef],
        contextProvider: @Sendable (FileRef) -> String? = { _ in nil }
    ) async {
        let capped = files.prefix(Self.maxItemsPerCategory)
        let items = capped.map { fileRef -> CSSearchableItem in
            self.makeItem(
                identifier: SpotlightDeepLink(category: .file, id: fileRef.id).identifier,
                title: fileRef.name,
                contentDescription: contextProvider(fileRef),
                category: .file
            )
        }
        await self.replace(items: items, in: .file)
    }

    // MARK: - Wipe / logout

    /// Removes all items in a category. Used by the org-switch flow
    /// to keep stale items out of Spotlight when the user signs in
    /// to a different tenant.
    public func deleteAll(in category: SpotlightCategory) async {
        for index in [self.index] + self.formerIndexes {
            do {
                try await index.deleteSearchableItems(
                    withDomainIdentifiers: [category.domainIdentifier]
                )
            } catch {
                let reason = error.localizedDescription
                Self.logger.error(
                    "Spotlight delete (\(category.rawValue, privacy: .public)) failed: \(reason, privacy: .public)"
                )
            }
        }
    }

    /// Removes every item across every category. Called by the
    /// logout flow + DSGVO "delete all local data".
    public func deleteAll() async {
        // One round trip per category, so they run together: sequentially
        // this is the slowest step of the sign-out.
        await withTaskGroup(of: Void.self) { group in
            for category in SpotlightCategory.allCases {
                group.addTask { await self.deleteAll(in: category) }
            }
        }
    }

    // MARK: - Internals

    /// Builds an item with PII-safe metadata. Centralizing the builder
    /// keeps the privacy invariant in a single place.
    private func makeItem(
        identifier: String,
        title: String,
        contentDescription: String?,
        category: SpotlightCategory
    ) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: UTType.text)
        attributes.title = title
        if let description = contentDescription, description.isEmpty == false {
            attributes.contentDescription = description
        }
        return CSSearchableItem(
            uniqueIdentifier: identifier,
            domainIdentifier: category.domainIdentifier,
            attributeSet: attributes
        )
    }

    /// Replace-all pattern: delete every item in the category, then
    /// index the fresh set. Simpler than diff-based updates and
    /// idempotent – the indexer is called after each sync round.
    private func replace(items: [CSSearchableItem], in category: SpotlightCategory) async {
        do {
            try await self.index.deleteSearchableItems(
                withDomainIdentifiers: [category.domainIdentifier]
            )
            try await self.index.indexSearchableItems(items)
            Self.logger.info(
                "Spotlight indexed: category=\(category.rawValue, privacy: .public) count=\(items.count, privacy: .public)"
            )
        } catch {
            Self.logger.error(
                "Spotlight index (\(category.rawValue, privacy: .public)) failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }
}
