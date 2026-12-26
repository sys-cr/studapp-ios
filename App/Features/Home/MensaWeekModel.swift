//
//  MensaWeekModel.swift
//  App / Features / Home
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the mensa week full view.
//
//  Shows one canteen's menu across a working week (Mon–Fri), with a day
//  strip and a canteen switcher over the institution's locations. Pages
//  between the current and the next week only – OpenMensa rarely publishes
//  further ahead. On a weekend it opens on the next week, because the
//  current week's plan is over. A week is loaded lazily per canteen the
//  first time it is shown, in one provider call (one days list plus the
//  meals of the open days), and kept by (canteen, day). Off-main fetches,
//  closed / no-plan are normal states.
//

import Foundation
import StudIpCore
import StudIpUI
import SwiftUI

@MainActor
@Observable
final class MensaWeekModel {
    private struct DayKey: Hashable {
        let canteenId: Int
        let day: Date
    }

    private struct WeekKey: Hashable {
        let canteenId: Int
        let weekIndex: Int
    }

    let canteenIds: [Int]
    /// Mon–Fri (start-of-day) of the current week (index 0) and the next
    /// week (index 1).
    let weeks: [[Date]]

    private(set) var canteenNames: [Int: String] = [:]
    var selectedCanteenId: Int
    var selectedDay: Date
    /// Index into ``weeks`` of the week on screen.
    private(set) var weekIndex: Int

    private var contents: [DayKey: MensaCard.Content] = [:]
    private var staleDates: [DayKey: Date] = [:]
    private var loadedWeeks: Set<WeekKey> = []

    private let provider: any MensaDataProviding
    private let calendar: Calendar
    private let today: Date

    init(
        provider: any MensaDataProviding,
        canteenIds: [Int],
        initialCanteenId: Int,
        calendar: Calendar = .current,
        today: Date = Date()
    ) {
        self.provider = provider
        self.canteenIds = canteenIds
        self.calendar = calendar
        self.selectedCanteenId = initialCanteenId
        let startOfToday = calendar.startOfDay(for: today)
        let weeks = Self.pagedWeeks(from: today, calendar: calendar)
        // On a weekend the current week's plan is over – open on the next one.
        let weekIndex = calendar.isDateInWeekend(today) ? 1 : 0
        self.today = startOfToday
        self.weeks = weeks
        self.weekIndex = weekIndex
        self.selectedDay = Self.defaultDay(in: weeks[weekIndex], today: startOfToday)
    }

    /// Mon–Fri of the week on screen.
    var days: [Date] {
        self.weeks[self.weekIndex]
    }

    /// Whether the next week is on screen (drives the header label).
    var isShowingNextWeek: Bool {
        self.weekIndex == 1
    }

    var canShowPreviousWeek: Bool {
        self.weekIndex > 0
    }

    var canShowNextWeek: Bool {
        self.weekIndex < self.weeks.count - 1
    }

    /// Localized Mon–Fri range of the week on screen, e.g. "21.–25. Sept. 2026".
    var weekRangeLabel: String {
        guard let first = self.days.first, let last = self.days.last else { return "" }
        let style = Date.IntervalFormatStyle(locale: self.calendar.locale ?? .current, calendar: self.calendar)
            .day()
            .month(.abbreviated)
            .year()
        return (first ..< last).formatted(style)
    }

    /// Content for the currently selected canteen + day.
    var selectedContent: MensaCard.Content {
        self.contents[DayKey(canteenId: self.selectedCanteenId, day: self.selectedDay)] ?? .loading
    }

    /// Fetch time of the selected day when it shows an outdated copy because
    /// OpenMensa could not be reached; `nil` for current data.
    var selectedStaleAsOf: Date? {
        self.staleDates[DayKey(canteenId: self.selectedCanteenId, day: self.selectedDay)]
    }

    /// Content for a strip day (drives the strip's "closed/no plan" hinting).
    func content(for day: Date) -> MensaCard.Content {
        self.contents[DayKey(canteenId: self.selectedCanteenId, day: day)] ?? .loading
    }

    /// Loads canteen names + the selected canteen's week, unless it is
    /// already there.
    func load() async {
        await self.loadNames()
        await self.loadWeekIfNeeded()
    }

    /// Switches canteen, keeping the week on screen and lazily loading it.
    func selectCanteen(_ id: Int) async {
        self.selectedCanteenId = id
        await self.loadWeekIfNeeded()
    }

    func showPreviousWeek() async {
        guard self.canShowPreviousWeek else { return }
        await self.showWeek(self.weekIndex - 1)
    }

    func showNextWeek() async {
        guard self.canShowNextWeek else { return }
        await self.showWeek(self.weekIndex + 1)
    }

    private func showWeek(_ index: Int) async {
        self.weekIndex = index
        self.selectedDay = Self.defaultDay(in: self.weeks[index], today: self.today)
        await self.loadWeekIfNeeded()
    }

    /// Today when it is a weekday of that week, otherwise the week's Monday.
    private static func defaultDay(in week: [Date], today: Date) -> Date {
        week.contains(today) ? today : (week.first ?? today)
    }

    // MARK: - Fetching

    /// Max canteen-name lookups at once – gentle on OpenMensa's rate limit
    /// (HTTP 429 on bursts), same reasoning as the home widget's carousel.
    private static let fetchConcurrency = 3

    private func loadNames() async {
        let pending = self.canteenIds.filter { self.canteenNames[$0] == nil }
        await withTaskGroup(of: (Int, String?).self) { group in
            var iterator = pending.makeIterator()

            func enqueueNext() {
                guard let id = iterator.next() else { return }
                group.addTask { [provider] in
                    await (id, try? provider.canteen(canteenId: id).name)
                }
            }

            for _ in 0 ..< min(Self.fetchConcurrency, pending.count) {
                enqueueNext()
            }

            while let (id, name) = await group.next() {
                self.canteenNames[id] = name ?? Self.fallbackName(id)
                enqueueNext()
            }
        }
    }

    private func loadWeekIfNeeded() async {
        let key = WeekKey(canteenId: self.selectedCanteenId, weekIndex: self.weekIndex)
        guard self.loadedWeeks.insert(key).inserted else { return }
        await self.loadDays(self.days, for: key.canteenId)
        // A failed week is asked for again the next time it is shown.
        if self.days(of: key).contains(where: { self.contents[$0] == .error }) { self.loadedWeeks.remove(key) }
    }

    private func days(of week: WeekKey) -> [DayKey] {
        self.weeks[week.weekIndex].map { DayKey(canteenId: week.canteenId, day: $0) }
    }

    private func loadDays(_ days: [Date], for canteenId: Int) async {
        let menus = await (try? self.provider.menus(canteenId: canteenId, on: days)) ?? [:]
        for day in days {
            let key = DayKey(canteenId: canteenId, day: day)
            self.contents[key] = Self.content(from: menus[day])
            self.staleDates[key] = menus[day]?.staleAsOf
        }
    }

    private nonisolated static func content(from menu: MensaDayMenu?) -> MensaCard.Content {
        switch menu?.state {
        case let .open(meals): .menu(meals)
        case .closed: .closed
        case .noPlan: .noPlan
        case .none: .error
        }
    }

    // MARK: - Calendar

    /// Mon–Fri (start-of-day) of the week containing `date` and of the week after.
    private static func pagedWeeks(from date: Date, calendar: Calendar) -> [[Date]] {
        var cal = calendar
        cal.firstWeekday = 2 // Monday
        guard let monday = cal.dateInterval(of: .weekOfYear, for: date)?.start else {
            return [[cal.startOfDay(for: date)], [cal.startOfDay(for: date)]]
        }
        return [0, 7].map { offset in
            (offset ..< offset + 5).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
        }
    }

    private static func fallbackName(_ id: Int) -> String {
        String(localized: "feat.mensa.location.fallback \(id)")
    }
}
