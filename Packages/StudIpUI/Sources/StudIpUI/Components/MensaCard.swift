//
//  MensaCard.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Presentational card body for one canteen's day menu.
//
//  Renders the day's dishes (name, category, diet/allergen notes, the prices
//  the feed actually supplies) and the three non-error empty states (closed /
//  no plan) plus loading and error. State only – no networking, no caching;
//  the host (home widget / week view) provides the resolved ``Content`` and an
//  optional retry. Designed to sit inside a `WidgetCard` or a sheet section.
//
//  Status is never conveyed by colour alone (icon + text), and prices are
//  plain text – accessible and high-contrast safe.
//

import StudIpCore
import SwiftUI

/// The body of a mensa day card. Compose inside a container (`WidgetCard`,
/// sheet, list section) which supplies the surrounding chrome + title.
public struct MensaCard: View {
    /// What to render. Maps the resolved day state onto a UI variant.
    public enum Content: Equatable, Sendable {
        /// Fetch in flight.
        case loading
        /// Open with dishes.
        case menu([Meal])
        /// Canteen closed that day.
        case closed
        /// Open / unknown but no menu published.
        case noPlan
        /// Transport or decode failure – offers retry.
        case error
    }

    private let content: Content
    private let showsEverything: Bool
    private let onRetry: (() -> Void)?

    /// - Parameters:
    ///   - content: The resolved day state.
    ///   - showsEverything: When `true`, every supplied price tier and every
    ///     note is shown (week full view); when `false`, only the student +
    ///     employee prices and the first notes (compact home widget).
    ///   - onRetry: Retry handler for the `error` state.
    public init(_ content: Content, showsEverything: Bool = false, onRetry: (() -> Void)? = nil) {
        self.content = content
        self.showsEverything = showsEverything
        self.onRetry = onRetry
    }

    /// Renders the variant matching the current content.
    public var body: some View {
        switch self.content {
        case .loading:
            self.loadingView
        case let .menu(meals):
            self.menuView(meals)
        case .closed:
            self.statusView(systemImage: "fork.knife", text: "feat.mensa.closed")
        case .noPlan:
            self.statusView(systemImage: "calendar.badge.exclamationmark", text: "feat.mensa.no_plan")
        case .error:
            self.errorView
        }
    }

    // MARK: - Loaded

    private func menuView(_ meals: [Meal]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            ForEach(meals) { meal in
                MensaMealRow(meal: meal, showsEverything: self.showsEverything)
                if meal.id != meals.last?.id {
                    Divider().opacity(0.4)
                }
            }
        }
    }

    // MARK: - Status / empty

    private func statusView(systemImage: String, text: LocalizedStringKey) -> some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: systemImage)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            Text(text)
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var loadingView: some View {
        HStack(spacing: Spacing.s) {
            ProgressView()
            Text("feat.mensa.loading")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    private var errorView: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            self.statusView(systemImage: "wifi.exclamationmark", text: "feat.mensa.error")
            if let onRetry {
                Button("feat.mensa.retry", action: onRetry)
                    .font(StudAppFont.subheadline)
                    .buttonStyle(.borderless)
            }
        }
    }
}

/// One dish row: name, category chip, diet/allergen notes, supplied prices.
/// The widget shows it short, the week view in full.
struct MensaMealRow: View {
    let meal: Meal
    /// Show every supplied price tier and note (week view) vs. a short row.
    var showsEverything: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(self.meal.name)
                .font(StudAppFont.subheadline)
                .fixedSize(horizontal: false, vertical: true)

            if !self.meal.category.isEmpty || !self.compactNotes.isEmpty {
                self.tagRow
            }

            // Allergens among them, so the full view cuts none.
            if self.showsEverything, !self.meal.notes.isEmpty {
                Text(verbatim: self.meal.notes.joined(separator: " · "))
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let prices = self.priceText {
                Text(prices)
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(self.a11yLabel)
    }

    /// Notes shown as tags: the first ones in the widget, none in the full
    /// view, which lists them all as text.
    private var compactNotes: ArraySlice<String> {
        self.showsEverything ? [] : self.meal.notes.prefix(3)
    }

    /// Category + note tags on one compact, single-line row. A count tells
    /// when the dish has more notes than fit.
    private var tagRow: some View {
        HStack(spacing: Spacing.xs) {
            if !self.meal.category.isEmpty {
                self.chip(self.meal.category, emphasized: true)
            }
            // By position: a canteen may list the same note twice, and
            // duplicate ids leave SwiftUI's diffing undefined.
            ForEach(Array(self.compactNotes.enumerated()), id: \.offset) { _, note in
                self.chip(note, emphasized: false)
            }
            if !self.showsEverything, self.meal.notes.count > self.compactNotes.count {
                self.chip("+\(self.meal.notes.count - self.compactNotes.count)", emphasized: false)
                    .layoutPriority(1)
            }
        }
        .lineLimit(1)
    }

    private func chip(_ text: String, emphasized: Bool) -> some View {
        Text(text)
            .font(StudAppFont.caption)
            .lineLimit(1)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xxs)
            .background(
                emphasized ? StudAppColor.accentSoft : StudAppColor.backgroundSecondary,
                in: Capsule()
            )
            .foregroundStyle(emphasized ? StudAppColor.accentStrong : StudAppColor.textSecondary)
    }

    /// Human price line, e.g. "Studis 2,30 € · Bedienstete 3,80 €". Only the
    /// keys the feed supplies are shown, in a stable audience order. `nil`
    /// when no price at all. In full mode all supplied tiers are listed.
    private var priceText: String? {
        let tiers = self.showsEverything ? Meal.priceTiers : Meal.compactPriceTiers
        let parts = self.meal.suppliedPrices(in: tiers).map { "\(Self.priceLabel($0.tier)) \(Self.currency($0.price))" }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Everything the feed says about the dish, also what the widget cuts.
    var a11yLabel: String {
        ([self.meal.name, self.meal.category] + self.meal.notes + [self.priceText ?? ""])
            .filter { $0.isEmpty == false }
            .joined(separator: ", ")
    }

    // MARK: - Formatting

    private static func currency(_ value: Double) -> String {
        value.formatted(.currency(code: "EUR"))
    }

    /// Localized audience label. Known tiers map to a translated string; an
    /// unknown key falls back to its capitalized raw form.
    private static func priceLabel(_ key: String) -> String {
        switch key {
        case "students": String(localized: "feat.mensa.price.students", bundle: .main)
        case "employees": String(localized: "feat.mensa.price.employees", bundle: .main)
        case "pupils": String(localized: "feat.mensa.price.pupils", bundle: .main)
        case "others": String(localized: "feat.mensa.price.others", bundle: .main)
        default: key.capitalized
        }
    }
}
