//
//  MensaWeekView.swift
//  App / Features / Home
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Full week view of the mensa menu: a canteen switcher (over the
//  institution's locations), a week pager (this week / next week), a
//  Mon–Fri day strip, and the selected day's
//  ``MensaCard`` with all supplied price tiers, and the source notice.
//  Presented as a sheet from the home widget.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct MensaWeekView: View {
    @State private var model: MensaWeekModel
    @Environment(\.dismiss) private var dismiss

    init(dataProvider: any MensaDataProviding, canteenIds: [Int], initialCanteenId: Int) {
        _model = State(initialValue: MensaWeekModel(
            provider: dataProvider,
            canteenIds: canteenIds,
            initialCanteenId: initialCanteenId
        ))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    if self.model.canteenIds.count > 1 {
                        self.canteenPicker
                    }
                    self.weekPager
                    self.weekStrip
                    MensaCard(self.model.selectedContent, showsEverything: true)
                        .padding(Spacing.l)
                        .background(
                            StudAppColor.backgroundSecondary,
                            in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        )
                    MensaSourceNotice(staleAsOf: self.model.selectedStaleAsOf)
                }
                .padding(Spacing.l)
            }
            .refreshable { await self.model.load() }
            .navigationTitle("feat.mensa.week.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        self.dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("feat.mensa.week.close.a11y")
                }
            }
            .task { await self.model.load() }
        }
    }

    // MARK: - Canteen switcher

    private var canteenPicker: some View {
        Picker("feat.mensa.week.location.label", selection: self.canteenBinding) {
            ForEach(self.model.canteenIds, id: \.self) { id in
                Text(self.model.canteenNames[id] ?? "")
                    .tag(id)
            }
        }
        .pickerStyle(.menu)
        .tint(StudAppColor.accent)
    }

    private var canteenBinding: Binding<Int> {
        Binding(
            get: { self.model.selectedCanteenId },
            set: { newID in Task { await self.model.selectCanteen(newID) } }
        )
    }

    // MARK: - Week pager

    private var weekPager: some View {
        HStack(spacing: Spacing.s) {
            self.pagerButton(
                systemImage: "chevron.left",
                a11yLabel: "feat.mensa.week.pager.previous.a11y",
                isEnabled: self.model.canShowPreviousWeek
            ) {
                await self.model.showPreviousWeek()
            }
            Text(self.model.isShowingNextWeek ? "feat.mensa.week.pager.next_week" : "feat.mensa.week.pager.this_week")
                .font(StudAppFont.headline)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(Text(verbatim: self.model.weekRangeLabel))
            self.pagerButton(
                systemImage: "chevron.right",
                a11yLabel: "feat.mensa.week.pager.next.a11y",
                isEnabled: self.model.canShowNextWeek
            ) {
                await self.model.showNextWeek()
            }
        }
    }

    private func pagerButton(
        systemImage: String,
        a11yLabel: LocalizedStringKey,
        isEnabled: Bool,
        action: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            Image(systemName: systemImage)
                .studAppSymbolFont(size: 17, weight: .semibold, relativeTo: .headline)
                .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
                .contentShape(Rectangle())
        }
        .tint(StudAppColor.accent)
        .disabled(!isEnabled)
        .accessibilityLabel(a11yLabel)
    }

    // MARK: - Day strip

    private var weekStrip: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(self.model.days, id: \.self) { day in
                self.dayButton(day)
            }
        }
    }

    private func dayButton(_ day: Date) -> some View {
        let isSelected = Calendar.current.isDate(day, inSameDayAs: self.model.selectedDay)
        return Button {
            self.model.selectedDay = day
        } label: {
            VStack(spacing: Spacing.xxs) {
                Text(Self.weekdayFormatter.string(from: day))
                    .font(StudAppFont.caption)
                Text(Self.dayNumberFormatter.string(from: day))
                    .font(StudAppFont.subheadline)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: HitTarget.minimum)
            .background(
                isSelected ? StudAppColor.accent : StudAppColor.backgroundSecondary,
                in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
            )
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Formatters

    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE")
        return f
    }()

    private static let dayNumberFormatter: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("d")
        return f
    }()
}

#if DEBUG
    #Preview("Mensa week") {
        MensaWeekView(
            dataProvider: MockMensaDataProvider.sampleCity(),
            canteenIds: [6, 7, 8],
            initialCanteenId: 6
        )
    }

    #Preview("Mensa week – Dark, XXL") {
        MensaWeekView(
            dataProvider: MockMensaDataProvider.sampleCity(),
            canteenIds: [6, 7, 8],
            initialCanteenId: 6
        )
        .preferredColorScheme(.dark)
        .environment(\.dynamicTypeSize, .accessibility3)
    }
#endif
