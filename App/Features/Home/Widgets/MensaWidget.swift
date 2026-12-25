//
//  MensaWidget.swift
//  App / Features / Home
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Home widget for the mensa day menu.
//
//  - `openmensa` provider → a swipeable location carousel of ``MensaCard``s,
//    starting on the favourite, with a page indicator, a "make favourite"
//    action and an accessible adjustable alternative to the swipe. Reduce
//    Motion swaps the slide for a cross-fade. A footer names OpenMensa as the
//    source and, for an outdated copy, when it was fetched.
//  - `link` provider → an "Open menu" tile opening the web menu page.
//  - otherwise → nothing.
//
//  Provider URLs are pre-validated upstream (`ExternalLinkSanitizer`); the
//  link tile re-checks https before opening, defence in depth.
//

import Combine
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct MensaWidget: View {
    /// The institution's mensa descriptor (from the org record).
    let provider: MensaProvider
    /// Live OpenMensa data source.
    let dataProvider: any MensaDataProviding
    /// Scope key for the favourite (per account / org).
    let accountScope: String
    /// Changes with every pull-to-refresh of the home tab.
    var refreshCount = 0

    var body: some View {
        switch self.provider.kind {
        case .openmensa where !self.provider.canteenIds.isEmpty:
            WidgetCard(title: "feat.home.mensa.title") {
                MensaCarousel(
                    canteenIds: self.provider.canteenIds,
                    dataProvider: self.dataProvider,
                    accountScope: self.accountScope,
                    refreshCount: self.refreshCount
                )
            }
        case .link:
            if let url = self.provider.url, ExternalLinkSanitizer.isSafe(url) {
                WidgetCard(title: "feat.home.mensa.title") {
                    MensaLinkTile(url: url)
                }
            }
        default:
            EmptyView()
        }
    }
}

/// Swipeable location carousel. Content-sizing (no `TabView`), so it fits a
/// dynamic widget card; honours Reduce Motion, and the header buttons step
/// through the locations for assistive technologies.
private struct MensaCarousel: View {
    @State private var model: MensaWidgetModel
    @State private var showingWeek = false
    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private let dataProvider: any MensaDataProviding
    private let canteenIds: [Int]
    private let refreshCount: Int

    init(canteenIds: [Int], dataProvider: any MensaDataProviding, accountScope: String, refreshCount: Int) {
        self.refreshCount = refreshCount
        self.dataProvider = dataProvider
        self.canteenIds = canteenIds
        _model = State(initialValue: MensaWidgetModel(
            provider: dataProvider,
            canteenIds: canteenIds,
            accountScope: accountScope
        ))
    }

    private var hasMultiple: Bool {
        self.model.pages.count > 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            self.header
            self.currentCard
            if self.hasMultiple { self.pageIndicator }
            MensaSourceNotice(staleAsOf: self.model.currentStaleAsOf)
        }
        .task { await self.model.loadIfNeeded() }
        .onChange(of: self.refreshCount) { Task { await self.model.reload() } }
        // A widget that stays on screen over midnight, or comes back from
        // the background the next morning, moves on to that day's menu.
        .onChange(of: self.scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await self.model.loadIfNeeded() }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)
        ) { _ in
            Task { await self.model.loadIfNeeded() }
        }
        .sheet(isPresented: self.$showingWeek) {
            MensaWeekView(
                dataProvider: self.dataProvider,
                canteenIds: self.canteenIds,
                initialCanteenId: self.model.currentCanteenId ?? self.canteenIds.first ?? 0
            )
        }
    }

    // MARK: - Header (location name + favourite)

    /// Location name on its own line, controls below: beside four 44 pt
    /// buttons a canteen name would be squeezed onto two short lines.
    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            self.locationName
            HStack(spacing: Spacing.s) { self.headerControls }
        }
    }

    private var locationName: some View {
        Text(self.currentName)
            .font(StudAppFont.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Step buttons around favourite and week plan.
    @ViewBuilder
    private var headerControls: some View {
        if self.hasMultiple {
            self.stepButton(systemImage: "chevron.left", label: "feat.home.mensa.prev") {
                self.model.goToPreviousPage()
            }
            .disabled(self.model.currentIndex == 0)
        }

        Button {
            self.model.markCurrentAsFavorite()
        } label: {
            Image(systemName: self.model.isCurrentFavorite ? "star.fill" : "star")
                .foregroundStyle(self.model.isCurrentFavorite ? StudAppColor.warning : StudAppColor.textSecondary)
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("feat.home.mensa.favorite.a11y")

        Button {
            self.showingWeek = true
        } label: {
            Image(systemName: "calendar")
                .foregroundStyle(StudAppColor.textSecondary)
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("feat.home.mensa.week.a11y")

        if self.hasMultiple {
            self.stepButton(systemImage: "chevron.right", label: "feat.home.mensa.next") {
                self.model.goToNextPage()
            }
            .disabled(self.model.currentIndex >= self.model.pages.count - 1)
        }
    }

    private func stepButton(systemImage: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                .frame(width: 28, height: 28)
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    // MARK: - Current card (carousel body)

    private var currentCard: some View {
        Group {
            if self.model.pages.indices.contains(self.model.currentIndex) {
                MensaCard(self.model.pages[self.model.currentIndex].content)
            } else {
                MensaCard(.loading)
            }
        }
        .id(self.model.currentIndex)
        .transition(self.reduceMotion ? .opacity : .push(from: .trailing))
        .animation(self.reduceMotion ? nil : .easeInOut(duration: 0.25), value: self.model.currentIndex)
        // The swipe is a shortcut for sighted users; VoiceOver and Switch
        // Control use the previous/next buttons in the header, so the card
        // itself is not an interactive element.
        .gesture(self.hasMultiple ? self.swipeGesture : nil)
        .accessibilityRespondsToUserInteraction(false)
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                if value.translation.width < -40 {
                    self.model.goToNextPage()
                } else if value.translation.width > 40 {
                    self.model.goToPreviousPage()
                }
            }
    }

    private var pageIndicator: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(self.model.pages.indices, id: \.self) { i in
                Circle()
                    .fill(i == self.model.currentIndex ? StudAppColor.accent : Color.secondary.opacity(0.3))
                    .frame(width: 6, height: 6)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private var currentName: String {
        self.model.pages.indices.contains(self.model.currentIndex)
            ? self.model.pages[self.model.currentIndex].name
            : ""
    }
}

/// "Open menu" tile for the `link` provider variant.
private struct MensaLinkTile: View {
    let url: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            self.openURL(self.url)
        } label: {
            HStack(spacing: Spacing.s) {
                Text("feat.home.mensa.open_web")
                Spacer()
                Image(systemName: "arrow.up.forward.app")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: HitTarget.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("feat.settings.hochschule.row.a11y_hint")
    }
}

#if DEBUG

    #Preview("Carousel (3 Standorte)") {
        ScrollView {
            MensaWidget(
                provider: MensaProvider(kind: .openmensa, canteenIds: [6, 7, 8]),
                dataProvider: MockMensaDataProvider.sampleHannover(),
                accountScope: "preview"
            )
            .padding()
        }
    }

    #Preview("Link-Kachel") {
        MensaWidget(
            provider: MensaProvider(kind: .link, url: URL.assert("https://studip.example.org/mensa")),
            dataProvider: MockMensaDataProvider(),
            accountScope: "preview"
        )
        .padding()
    }

#endif
