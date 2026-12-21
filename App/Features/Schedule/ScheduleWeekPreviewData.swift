//
//  ScheduleWeekPreviewData.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Preview data for the ``ScheduleWeekView`` `#Preview` macros.
//  Gated by `#if DEBUG`; the production path uses the real
//  ``ScheduleWeekViewModel`` with repository wiring.
//

import Foundation
import StudIpCore

#if DEBUG

    enum ScheduleWeekPreviewData {
        // MARK: - States

        static var empty: ScheduleWeekRenderModel {
            ScheduleWeekRenderModel(
                state: .loaded,
                days: emptyDays()
            )
        }

        static var loading: ScheduleWeekRenderModel {
            ScheduleWeekRenderModel(
                state: .loading,
                days: emptyDays()
            )
        }

        static func error(messageKey: String) -> ScheduleWeekRenderModel {
            ScheduleWeekRenderModel(
                state: .error(messageKey: messageKey),
                days: self.emptyDays()
            )
        }

        /// Timetable with ~8 typical slots, one of them every other week.
        static func loadedWeek() -> ScheduleWeekRenderModel {
            ScheduleWeekRenderModel(
                state: .loaded,
                days: self.filledDays(highlightTuesday: false)
            )
        }

        /// Week view with Tuesday highlighted as today's weekday.
        static func loadedWithToday() -> ScheduleWeekRenderModel {
            ScheduleWeekRenderModel(
                state: .loaded,
                days: self.filledDays(highlightTuesday: true)
            )
        }

        // MARK: - Builder

        private static func emptyDays() -> [ScheduleWeekRenderModel.DayColumn] {
            self.weekdayShortNames.enumerated().map { index, name in
                ScheduleWeekRenderModel.DayColumn(weekday: index + 1, dayShort: name, isToday: false, blocks: [])
            }
        }

        // Preview-only fixture: flat literal table of weekly schedule
        // blocks. Splitting would obscure the "this is the demo
        // timetable" reading; keep as one declarative block.
        // swiftlint:disable:next function_body_length
        private static func filledDays(highlightTuesday: Bool) -> [ScheduleWeekRenderModel.DayColumn] {
            let blocksPerDay: [Int: [ScheduleWeekRenderModel.Block]] = [
                1: [ // Monday
                    self.block(
                        id: "mo-1", title: "Mathematik I",
                        location: "Hörsaal 3",
                        start: self.minutes(8, 15), end: self.minutes(9, 45),
                        colorGroup: 2,
                        voLabel: "Mo, 08:15 bis 09:45, Mathematik I, Hörsaal 3"
                    ),
                    self.block(
                        id: "mo-2", title: "Programmierung",
                        location: "Lab 1.4",
                        start: self.minutes(10, 15), end: self.minutes(11, 45),
                        colorGroup: 7,
                        voLabel: "Mo, 10:15 bis 11:45, Programmierung, Lab 1.4"
                    )
                ],
                2: [ // Tuesday
                    self.block(
                        id: "di-1", title: "Lineare Algebra",
                        location: "Audimax",
                        start: self.minutes(8, 15), end: self.minutes(9, 45),
                        colorGroup: 2,
                        voLabel: "Di, 08:15 bis 09:45, Lineare Algebra, Audimax"
                    ),
                    self.block(
                        id: "di-2", title: "Analysis I",
                        location: "Hörsaal 1",
                        start: self.minutes(10, 15), end: self.minutes(11, 45),
                        colorGroup: 1,
                        voLabel: "Di, 10:15 bis 11:45, Analysis I, Hörsaal 1"
                    ),
                    self.block(
                        id: "di-3", title: "Selbststudium",
                        location: nil,
                        start: self.minutes(14, 0), end: self.minutes(15, 30),
                        colorGroup: 0,
                        voLabel: "Di, 14:00 bis 15:30, Selbststudium"
                    )
                ],
                3: [ // Wednesday
                    self.block(
                        id: "mi-1", title: "Datenbanken",
                        location: "Hörsaal 2",
                        start: self.minutes(12, 15), end: self.minutes(13, 45),
                        colorGroup: 5,
                        weekInterval: 2,
                        voLabel: "Mi, 12:15 bis 13:45, Datenbanken, Hörsaal 2"
                    )
                ],
                4: [ // Thursday
                    self.block(
                        id: "do-1", title: "Software Engineering",
                        location: "Hörsaal 3",
                        start: self.minutes(8, 15), end: self.minutes(9, 45),
                        colorGroup: 3,
                        voLabel: "Do, 08:15 bis 09:45, Software Engineering, Hörsaal 3"
                    ),
                    self.block(
                        id: "do-2", title: "Englisch B2",
                        location: "Sprachenzentrum",
                        start: self.minutes(16, 0), end: self.minutes(17, 30),
                        colorGroup: 6,
                        voLabel: "Do, 16:00 bis 17:30, Englisch B2, Sprachenzentrum"
                    )
                ],
                5: [ // Friday
                    self.block(
                        id: "fr-1", title: "Tutorium Mathe",
                        location: "Lab 1.4",
                        start: self.minutes(10, 15), end: self.minutes(11, 0),
                        colorGroup: 4,
                        voLabel: "Fr, 10:15 bis 11:00, Tutorium Mathe, Lab 1.4"
                    ),
                    self.block(
                        id: "fr-2", title: "Sprechstunde Prof. Müller",
                        location: "Büro 2.103",
                        start: self.minutes(13, 0), end: self.minutes(13, 30),
                        colorGroup: 1,
                        voLabel: "Fr, 13:00 bis 13:30, Sprechstunde Prof. Müller, Büro 2.103"
                    )
                ]
            ]

            return self.weekdayShortNames.enumerated().map { index, name in
                let weekday = index + 1
                return ScheduleWeekRenderModel.DayColumn(
                    weekday: weekday,
                    dayShort: name,
                    isToday: highlightTuesday && weekday == 2,
                    blocks: blocksPerDay[weekday] ?? []
                )
            }
        }

        // MARK: - Helpers

        private static let weekdayShortNames: [String] = ["Mo", "Di", "Mi", "Do", "Fr"]

        private static func minutes(_ hour: Int, _ minute: Int) -> Int {
            (hour - ScheduleWeekLayout.firstHour) * 60 + minute
        }

        private static func block(
            id: String,
            title: String,
            location: String?,
            start: Int,
            end: Int,
            colorGroup: Int,
            weekInterval: Int = 1,
            voLabel: String
        ) -> ScheduleWeekRenderModel.Block {
            ScheduleWeekRenderModel.Block(
                id: id,
                title: title,
                location: location,
                startMinutes: start,
                endMinutes: end,
                colorGroup: colorGroup,
                weekInterval: weekInterval,
                voiceOverLabel: voLabel
            )
        }
    }

#endif
