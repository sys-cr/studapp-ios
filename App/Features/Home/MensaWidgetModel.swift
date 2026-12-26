//
//  MensaWidgetModel.swift
//  App / Features / Home
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the mensa home widget (openmensa provider).
//
//  Fetches each location's name + today's menu off the main actor, maps them
//  onto presentational ``MensaCard/Content`` pages, and tracks the carousel
//  position + favourite. Closed / no-plan are normal states, not errors. One
//  fetch per day and pull-to-refresh – no polling; the provider's on-device
//  cache answers within the hour without a request.
//

import Foundation
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

@MainActor
@Observable
final class MensaWidgetModel {
    /// One carousel page: a canteen and its resolved day card.
    struct Page: Identifiable {
        let canteenId: Int
        var name: String
        var content: MensaCard.Content
        /// Fetch time of an outdated copy shown because OpenMensa could not
        /// be reached; `nil` for current data.
        var staleAsOf: Date?
        var id: Int {
            self.canteenId
        }
    }

    private(set) var pages: [Page]
    /// Index of the visible page in ``pages``.
    var currentIndex: Int

    private let provider: any MensaDataProviding
    private let canteenIds: [Int]
    private let accountScope: String
    private let prefs: MensaPreferenceRepository
    /// Stored favourite, mirrored here so the star redraws when it changes
    /// (the defaults store is not observed).
    private var favoriteCanteenId: Int?
    private let now: () -> Date
    /// Start of the day the pages belong to; `nil` before the first load.
    private var loadedDay: Date?
    /// Counts loads; only the latest one fills the pages.
    private var loadGeneration = 0

    init(
        provider: any MensaDataProviding,
        canteenIds: [Int],
        accountScope: String,
        prefs: MensaPreferenceRepository = MensaPreferenceRepository(),
        now: @escaping () -> Date = Date.init
    ) {
        self.provider = provider
        self.canteenIds = canteenIds
        self.accountScope = accountScope
        self.prefs = prefs
        self.now = now

        // Loading placeholders, ordered with the favourite first so the
        // carousel opens on it.
        let favourite = prefs.favoriteCanteenId(accountHash: accountScope, available: canteenIds)
        self.pages = canteenIds.map { Page(canteenId: $0, name: "", content: .loading) }
        self.currentIndex = favourite.flatMap { canteenIds.firstIndex(of: $0) } ?? 0
        self.favoriteCanteenId = favourite
    }

    /// Canteen id currently shown.
    var currentCanteenId: Int? {
        self.pages.indices.contains(self.currentIndex) ? self.pages[self.currentIndex].canteenId : nil
    }

    /// Fetch time of the visible page when it shows an outdated copy.
    var currentStaleAsOf: Date? {
        self.pages.indices.contains(self.currentIndex) ? self.pages[self.currentIndex].staleAsOf : nil
    }

    /// Whether the visible page is the stored favourite.
    var isCurrentFavorite: Bool {
        self.currentCanteenId != nil && self.currentCanteenId == self.favoriteCanteenId
    }

    /// Fetches every page once a day, and again while one of them failed.
    /// Safe to call repeatedly (`onAppear`).
    func loadIfNeeded() async {
        let isCurrent = self.loadedDay == Calendar.current.startOfDay(for: self.now())
        guard isCurrent == false || self.pages.contains(where: { $0.content == .error }) else { return }
        await self.reload()
    }

    /// Fetches every page again. The shown menus stay until the answer is
    /// there, unless they belong to another day.
    func reload() async {
        let date = self.now()
        let day = Calendar.current.startOfDay(for: date)
        if self.loadedDay != day {
            for index in self.pages.indices {
                self.pages[index].content = .loading
                self.pages[index].staleAsOf = nil
            }
        }
        self.loadedDay = day
        self.loadGeneration += 1
        let generation = self.loadGeneration

        let resolved = await self.fetchAll(date: date)
        guard generation == self.loadGeneration else { return }
        guard Task.isCancelled == false else {
            // The widget left the screen; its next appearance loads.
            self.loadedDay = nil
            return
        }
        // Re-map onto the existing order so the favourite start index holds.
        self.pages = self.canteenIds.map { id in
            resolved[id] ?? Page(canteenId: id, name: Self.fallbackName(id), content: .error)
        }
    }

    /// Pins the visible canteen as the favourite.
    func markCurrentAsFavorite() {
        guard let id = self.currentCanteenId else { return }
        self.prefs.setFavoriteCanteenId(id, accountHash: self.accountScope)
        self.favoriteCanteenId = id
    }

    func goToPreviousPage() {
        self.currentIndex = max(0, self.currentIndex - 1)
    }

    func goToNextPage() {
        self.currentIndex = min(self.pages.count - 1, self.currentIndex + 1)
    }

    // MARK: - Fetching

    /// Max canteens fetched at once. OpenMensa rate-limits bursts (HTTP 429);
    /// an institution with many canteens would otherwise fan out enough
    /// parallel requests to trip the limit and leave cards empty.
    private static let fetchConcurrency = 3

    private func fetchAll(date: Date) async -> [Int: Page] {
        await withTaskGroup(of: Page.self) { group in
            var iterator = self.canteenIds.makeIterator()

            func enqueueNext() {
                guard let id = iterator.next() else { return }
                group.addTask { [provider] in
                    await Self.fetchPage(id: id, provider: provider, date: date)
                }
            }

            for _ in 0 ..< min(Self.fetchConcurrency, self.canteenIds.count) {
                enqueueNext()
            }

            var result: [Int: Page] = [:]
            while let page = await group.next() {
                result[page.canteenId] = page
                enqueueNext()
            }
            return result
        }
    }

    private static func fetchPage(
        id: Int,
        provider: any MensaDataProviding,
        date: Date
    ) async -> Page {
        async let menuTask = try? provider.dayMenu(canteenId: id, on: date)
        async let canteenTask = try? provider.canteen(canteenId: id)
        let menu = await menuTask
        let name = await canteenTask?.name ?? Self.fallbackName(id)

        let content: MensaCard.Content = switch menu?.state {
        case let .open(meals): .menu(meals)
        case .closed: .closed
        case .noPlan: .noPlan
        case .none: .error
        }
        return Page(canteenId: id, name: name, content: content, staleAsOf: menu?.staleAsOf)
    }

    private static func fallbackName(_ id: Int) -> String {
        String(localized: "feat.mensa.location.fallback \(id)")
    }
}
