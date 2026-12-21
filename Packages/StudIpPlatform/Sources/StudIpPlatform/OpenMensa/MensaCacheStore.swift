//
//  MensaCacheStore.swift
//  StudIpPlatform / OpenMensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  On-device cache of OpenMensa answers: per institution and canteen one
//  small JSON file with the canteen's name and the status and dishes of each
//  day. Lives in the Caches directory, which is not backed up and which the
//  system may empty – everything here can be fetched again.
//
//  Menus are public, but which canteens a device asks for reveals the
//  university, so the cache is account data in the sense of sign-out: the
//  logout empties it (`DeviceTraces`), and a write for one institution
//  removes whatever another one left behind.
//

import Foundation
import StudIpCore

/// One canteen's cached OpenMensa data.
struct MensaCacheEntry: Codable, Equatable {
    /// Bumped when the shape changes; a file of another version is dropped.
    static let currentSchema = 1

    var schema = Self.currentSchema
    var canteen: CachedCanteen?
    /// Days keyed by `YYYY-MM-DD`.
    var days: [String: CachedDay] = [:]

    var isEmpty: Bool {
        self.canteen == nil && self.days.isEmpty
    }
}

/// A canteen's name and when it was fetched.
struct CachedCanteen: Codable, Equatable {
    var canteen: Canteen
    var fetchedAt: Date
}

/// One day of one canteen: its status from the days list and, for an open
/// day, its dishes. Status and dishes come from different requests, so each
/// carries its own fetch time.
struct CachedDay: Codable, Equatable {
    enum Status: String, Codable {
        /// Listed and not closed – dishes come from the meals request.
        case open
        /// Listed with `closed: true`.
        case closed
        /// Not in the days list, or the meals request answered 204 / 404.
        case noPlan
    }

    private(set) var status: Status
    private(set) var statusFetchedAt: Date
    private(set) var meals: [Meal]?
    private(set) var mealsFetchedAt: Date?

    init(status: Status, statusFetchedAt: Date, meals: [Meal]? = nil, mealsFetchedAt: Date? = nil) {
        self.status = status
        self.statusFetchedAt = statusFetchedAt
        self.meals = status == .open ? meals : nil
        self.mealsFetchedAt = status == .open ? mealsFetchedAt : nil
    }

    /// Records a fresh status. Dishes stay for an open day – they keep their
    /// own fetch time – and are dropped otherwise.
    mutating func setStatus(_ status: Status, at date: Date) {
        self.status = status
        self.statusFetchedAt = date
        if status != .open {
            self.meals = nil
            self.mealsFetchedAt = nil
        }
    }

    /// Records the dishes of an open day.
    mutating func setMeals(_ meals: [Meal], at date: Date) {
        guard self.status == .open else { return }
        self.meals = meals
        self.mealsFetchedAt = date
    }

    /// The older of the two fetch times that make up what is shown.
    var shownAsOf: Date? {
        switch self.status {
        case .closed, .noPlan: self.statusFetchedAt
        case .open: self.mealsFetchedAt.map { min($0, self.statusFetchedAt) }
        }
    }

    /// Combines two copies of the same day, each part from the newer fetch.
    func merged(with other: CachedDay) -> CachedDay {
        var result = other.statusFetchedAt > self.statusFetchedAt ? other : self
        guard result.status == .open else { return result }
        let candidates = [self, other].filter { $0.mealsFetchedAt != nil }
        if let newest = candidates
            .max(by: { ($0.mealsFetchedAt ?? .distantPast) < ($1.mealsFetchedAt ?? .distantPast) }),
            let meals = newest.meals, let at = newest.mealsFetchedAt {
            result.meals = meals
            result.mealsFetchedAt = at
        }
        return result
    }
}

/// File-backed store of `MensaCacheEntry` values, one file per
/// institution and canteen.
public actor MensaCacheStore {
    /// The instance the app shares.
    public static let shared = MensaCacheStore()

    /// `Caches/OpenMensa` – not backed up, may be purged by the system.
    public static var defaultDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("OpenMensa", isDirectory: true)
    }

    private let directory: URL
    /// Bumped by ``clearAll()``. A write prepared before the clear carries
    /// the old value and is dropped, so a fetch still running at sign-out
    /// cannot put the previous institution's data back.
    private var generation: UInt64 = 0

    /// Creates a store rooted at `directory`.
    public init(directory: URL = MensaCacheStore.defaultDirectory) {
        self.directory = directory
    }

    // MARK: - Read / write

    /// The cached entry (empty when there is none) and the generation to
    /// hand back to ``merge(_:scope:canteenId:generation:retaining:)``.
    func load(scope: String, canteenId: Int) -> (entry: MensaCacheEntry, generation: UInt64) {
        let url = self.fileURL(scope: scope, canteenId: canteenId)
        guard let data = try? Data(contentsOf: url) else { return (MensaCacheEntry(), self.generation) }
        guard let entry = try? JSONDecoder().decode(MensaCacheEntry.self, from: data),
              entry.schema == MensaCacheEntry.currentSchema else {
            try? FileManager.default.removeItem(at: url)
            return (MensaCacheEntry(), self.generation)
        }
        return (entry, self.generation)
    }

    /// Merges `patch` into the stored entry – each day and the canteen name
    /// from whichever copy was fetched later – and drops days outside
    /// `retaining` (`YYYY-MM-DD` keys). Removes the data of every
    /// other institution. No-op when the store was cleared since `generation`
    /// was read.
    func merge(
        _ patch: MensaCacheEntry,
        scope: String,
        canteenId: Int,
        generation: UInt64,
        retaining: Range<String>
    ) {
        guard generation == self.generation else { return }
        var entry = self.load(scope: scope, canteenId: canteenId).entry
        if let canteen = patch.canteen, canteen.fetchedAt >= (entry.canteen?.fetchedAt ?? .distantPast) {
            entry.canteen = canteen
        }
        for (key, day) in patch.days {
            entry.days[key] = entry.days[key].map { $0.merged(with: day) } ?? day
        }
        entry.days = entry.days.filter { retaining.contains($0.key) }

        let url = self.fileURL(scope: scope, canteenId: canteenId)
        self.removeOtherScopes(keeping: url.deletingLastPathComponent())
        if entry.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try JSONEncoder().encode(entry).write(to: url, options: .atomic)
        } catch {
            // A cache that cannot be written only costs a request next time.
        }
    }

    // MARK: - Wipe

    /// Removes everything. Part of the sign-out.
    public func clearAll() {
        self.generation &+= 1
        try? FileManager.default.removeItem(at: self.directory)
    }

    /// Whether anything is cached – for the sign-out check.
    public func hasEntries() -> Bool {
        let files = FileManager.default.enumerator(at: self.directory, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "json" } ?? []
        return files.isEmpty == false
    }

    // MARK: - Paths

    private func fileURL(scope: String, canteenId: Int) -> URL {
        let folder = PathSanitizer.sanitizeName(scope.isEmpty ? "_" : scope)
        return self.directory
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent("\(canteenId).json", isDirectory: false)
    }

    private func removeOtherScopes(keeping current: URL) {
        let fileManager = FileManager.default
        guard let folders = try? fileManager.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil)
        else { return }
        for folder in folders where folder.standardizedFileURL.path != current.standardizedFileURL.path {
            try? fileManager.removeItem(at: folder)
        }
    }
}
