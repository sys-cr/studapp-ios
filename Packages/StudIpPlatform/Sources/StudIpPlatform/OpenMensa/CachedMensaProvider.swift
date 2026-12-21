//
//  CachedMensaProvider.swift
//  StudIpPlatform / OpenMensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  ``MensaDataProviding`` over OpenMensa with an on-device cache.
//
//  Requests: per canteen one days list for two weeks (status of every day,
//  closed flag; a date absent from the list has no plan), then the meals of
//  each open day that is actually shown. A day is fresh for an hour
//  and then fetched again; a canteen name for a week.
//
//  Offline fallback: when OpenMensa cannot be reached, answers 429 / 5xx or
//  sends a body that does not parse, the last cached copy is served and
//  marked with its fetch time. Any other 4xx serves nothing – the server said
//  the request is wrong, an old copy would show what no longer exists.
//

import Foundation
import StudIpCore

/// Creates institution-scoped mensa providers sharing one transport and one
/// cache.
public struct MensaService: Sendable {
    private let fetcher: any OpenMensaFetching
    private let store: MensaCacheStore
    private let calendar: Calendar
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - fetcher: Default the public OpenMensa API.
    ///   - store: Default the shared on-device cache.
    ///   - calendar: Calendar the days are formatted in.
    ///   - now: Clock, injectable for tests.
    public init(
        fetcher: any OpenMensaFetching = OpenMensaClient(),
        store: MensaCacheStore = .shared,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.fetcher = fetcher
        self.store = store
        self.calendar = calendar
        self.now = now
    }

    /// A provider whose cache entries belong to the institution `orgScope`.
    public func provider(orgScope: String) -> any MensaDataProviding {
        CachedMensaProvider(
            fetcher: self.fetcher,
            store: self.store,
            scope: orgScope,
            calendar: self.calendar,
            now: self.now
        )
    }
}

/// OpenMensa data for one institution, cached on the device.
public struct CachedMensaProvider: MensaDataProviding {
    /// How long a day's status and dishes are used without asking again.
    public static let dayFreshness: TimeInterval = 60 * 60
    /// How long a canteen's name is used without asking again. Names change
    /// about never; a week keeps the requests down to the menus.
    public static let canteenFreshness: TimeInterval = 7 * 24 * 60 * 60
    /// Calendar days one days-list request covers: this week and the next,
    /// all the week view pages through.
    static let windowDays = 14
    /// Calendar days kept per canteen, from this week's Monday.
    static let retainedDays = 21

    private let fetcher: any OpenMensaFetching
    private let store: MensaCacheStore
    private let scope: String
    private let calendar: Calendar
    private let now: @Sendable () -> Date

    init(
        fetcher: any OpenMensaFetching,
        store: MensaCacheStore,
        scope: String,
        calendar: Calendar,
        now: @escaping @Sendable () -> Date
    ) {
        self.fetcher = fetcher
        self.store = store
        self.scope = scope
        var calendar = calendar
        calendar.firstWeekday = 2 // Monday – the window starts on a week.
        self.calendar = calendar
        self.now = now
    }

    // MARK: - Menus

    public func menus(canteenId: Int, on days: [Date]) async throws -> [Date: MensaDayMenu] {
        guard !days.isEmpty else { return [:] }
        let now = self.now()
        let (cached, generation) = await self.store.load(scope: self.scope, canteenId: canteenId)
        let requested = days.map { (date: $0, key: self.key(for: $0)) }

        var run = Refresh(current: cached)
        await self.refreshStatus(of: requested, canteenId: canteenId, now: now, into: &run)
        await self.refreshMeals(of: Set(requested.map(\.key)), canteenId: canteenId, now: now, into: &run)

        let patch = run.patch
        let current = run.current
        let failures = run.failures
        if !patch.days.isEmpty {
            await self.save(patch, canteenId: canteenId, generation: generation, now: now)
        }
        return try Self.resolve(requested, canteenId: canteenId, entry: current, failures: failures, now: now)
    }

    /// What one ``menus(canteenId:on:)`` call learned: the cache as it now
    /// stands, the part to write back, and the days that failed.
    private struct Refresh {
        var current: MensaCacheEntry
        var patch = MensaCacheEntry()
        var failures: [String: MensaError] = [:]

        mutating func record(_ day: CachedDay, for key: String) {
            self.current.days[key] = day
            self.patch.days[key] = day
        }
    }

    /// Status of every requested day whose status is not fresh – one
    /// days-list request covering this and the next week.
    private func refreshStatus(
        of requested: [(date: Date, key: String)],
        canteenId: Int,
        now: Date,
        into run: inout Refresh
    ) async {
        let current = run.current
        let outdated = requested.filter { !Self.isFresh(current.days[$0.key]?.statusFetchedAt, now, Self.dayFreshness) }
        guard !outdated.isEmpty else { return }
        let window = self.window(covering: outdated.map(\.date))
        do {
            let planned = try await self.fetcher.days(canteenId: canteenId, start: window[0], limit: window.count)
            let closedByDay = Dictionary(planned.map { ($0.date, $0.closed) }, uniquingKeysWith: { first, _ in first })
            for key in window {
                let status: CachedDay.Status = closedByDay[key].map { $0 ? .closed : .open } ?? .noPlan
                var day = run.current.days[key] ?? CachedDay(status: status, statusFetchedAt: now)
                day.setStatus(status, at: now)
                run.record(day, for: key)
            }
        } catch let error as MensaError {
            for entry in outdated {
                run.failures[entry.key] = error
            }
        } catch {
            for entry in outdated {
                run.failures[entry.key] = .transport
            }
        }
    }

    /// Dishes of each wanted open day whose dishes are not fresh.
    private func refreshMeals(of wanted: Set<String>, canteenId: Int, now: Date, into run: inout Refresh) async {
        for key in wanted.sorted() where run.failures[key] == nil {
            guard var day = run.current.days[key], day.status == .open,
                  !Self.isFresh(day.mealsFetchedAt, now, Self.dayFreshness) else { continue }
            do {
                if let meals = try await self.fetcher.meals(canteenId: canteenId, day: key) {
                    day.setMeals(meals, at: now)
                } else {
                    day.setStatus(.noPlan, at: now)
                }
                run.record(day, for: key)
            } catch let error as MensaError {
                run.failures[key] = error
            } catch {
                run.failures[key] = .transport
            }
        }
    }

    /// Maps the requested days onto menus: fresh ones as they are, failed
    /// ones from the cached copy where the failure allows it.
    private static func resolve(
        _ requested: [(date: Date, key: String)],
        canteenId: Int,
        entry: MensaCacheEntry,
        failures: [String: MensaError],
        now: Date
    ) throws -> [Date: MensaDayMenu] {
        var result: [Date: MensaDayMenu] = [:]
        var firstError: MensaError?
        for (date, key) in requested {
            let failure = failures[key]
            if let failure, !failure.allowsStaleFallback {
                firstError = firstError ?? failure
                continue
            }
            guard let day = entry.days[key],
                  let menu = self.menu(of: day, canteenId: canteenId, date: date, stale: failure != nil) else {
                firstError = firstError ?? failure ?? .malformedResponse
                continue
            }
            result[date] = menu
        }
        if result.isEmpty, let firstError { throw firstError }
        return result
    }

    private static func menu(of day: CachedDay, canteenId: Int, date: Date, stale: Bool) -> MensaDayMenu? {
        let asOf = stale ? day.shownAsOf : nil
        switch day.status {
        case .closed:
            return MensaDayMenu(canteenId: canteenId, date: date, closed: true, meals: [], staleAsOf: asOf)
        case .noPlan:
            return MensaDayMenu(canteenId: canteenId, date: date, closed: false, meals: [], staleAsOf: asOf)
        case .open:
            guard let meals = day.meals else { return nil }
            return MensaDayMenu(canteenId: canteenId, date: date, closed: false, meals: meals, staleAsOf: asOf)
        }
    }

    // MARK: - Canteen

    public func canteen(canteenId: Int) async throws -> Canteen {
        let now = self.now()
        let (cached, generation) = await self.store.load(scope: self.scope, canteenId: canteenId)
        if let entry = cached.canteen, Self.isFresh(entry.fetchedAt, now, Self.canteenFreshness) {
            return entry.canteen
        }
        do {
            let canteen = try await self.fetcher.canteen(canteenId: canteenId)
            var patch = MensaCacheEntry()
            patch.canteen = CachedCanteen(canteen: canteen, fetchedAt: now)
            await self.save(patch, canteenId: canteenId, generation: generation, now: now)
            return canteen
        } catch let error as MensaError {
            if error.allowsStaleFallback, let entry = cached.canteen { return entry.canteen }
            throw error
        }
    }

    // MARK: - Helpers

    /// `true` when `fetchedAt` lies less than `maxAge` in the past. A time in
    /// the future (the clock was set back) counts as outdated.
    static func isFresh(_ fetchedAt: Date?, _ now: Date, _ maxAge: TimeInterval) -> Bool {
        guard let fetchedAt else { return false }
        let age = now.timeIntervalSince(fetchedAt)
        return age >= 0 && age < maxAge
    }

    private func key(for date: Date) -> String {
        OpenMensaDecoder.dayPathComponent(for: date, calendar: self.calendar)
    }

    /// Day keys from the Monday of the earliest date on, at least
    /// ``windowDays`` and through the latest date.
    func window(covering dates: [Date]) -> [String] {
        guard let first = dates.min(), let last = dates.max() else { return [] }
        let monday = self.monday(of: first)
        let span = (self.calendar.dateComponents([.day], from: monday, to: self.calendar.startOfDay(for: last))
            .day ?? 0) + 1
        let count = max(Self.windowDays, span)
        return (0 ..< count).compactMap { offset in
            self.calendar.date(byAdding: .day, value: offset, to: monday).map(self.key(for:))
        }
    }

    private func monday(of date: Date) -> Date {
        self.calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? self.calendar.startOfDay(for: date)
    }

    private func save(_ patch: MensaCacheEntry, canteenId: Int, generation: UInt64, now: Date) async {
        let monday = self.monday(of: now)
        let until = self.calendar.date(byAdding: .day, value: Self.retainedDays, to: monday) ?? monday
        await self.store.merge(
            patch,
            scope: self.scope,
            canteenId: canteenId,
            generation: generation,
            retaining: self.key(for: monday) ..< self.key(for: until)
        )
    }
}
