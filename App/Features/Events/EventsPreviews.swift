//
//  EventsPreviews.swift
//  App / Features / Events
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Preview stack.
//
//  Required states:
//  empty / loading / loaded / error / dark / dynamicTypeXXL / reduceMotion.
//
//  Reduce-Motion view is read-only in the EnvironmentValue (same as
//  CoursesPreviews / AnnouncementsPreviews): marker as a loaded variant
//  with a comment.
//
//  Gated by `#if DEBUG`; the `extension Event` static mock instances
//  would otherwise be linked into release builds.
//

#if DEBUG

    import StudIpCore
    import StudIpUI
    import SwiftUI

    // MARK: - Mock data

    extension Event {
        private static func mockDate(_ daysFromNow: Double, hour: Int, minute: Int = 0) -> Date {
            let calendar = Calendar.current
            let base = calendar.startOfDay(for: Date().addingTimeInterval(daysFromNow * 86_400))
            return calendar.date(
                bySettingHour: hour,
                minute: minute,
                second: 0,
                of: base
            ) ?? base
        }

        static let previewVorlesungHeute = Event(
            id: "preview-vorlesung-heute",
            orgId: "preview-nord",
            courseId: "course-informatik-1",
            title: "Vorlesung Informatik 1",
            descriptionHtml: "<p>Pflichtveranstaltung – bringen Sie Laptop mit.</p>",
            descriptionPlain: "Pflichtveranstaltung – bringen Sie Laptop mit.",
            location: "HS 1, Welfengarten",
            categories: ["Vorlesung"],
            start: mockDate(0, hour: 10),
            end: mockDate(0, hour: 12),
            mkdate: mockDate(-30, hour: 9),
            chdate: mockDate(-7, hour: 14)
        )

        static let previewUebungHeute = Event(
            id: "preview-uebung-heute",
            orgId: "preview-nord",
            courseId: "course-informatik-1",
            title: "Übung Informatik 1 – Gruppe A",
            descriptionHtml: "",
            descriptionPlain: "",
            location: "Raum E033, Appelstraße",
            categories: ["Übung"],
            start: mockDate(0, hour: 14),
            end: mockDate(0, hour: 16),
            mkdate: mockDate(-30, hour: 9),
            chdate: mockDate(-30, hour: 9)
        )

        static let previewKlausurMorgen = Event(
            id: "preview-klausur-morgen",
            orgId: "preview-nord",
            courseId: "course-lineare-algebra",
            title: "Abschlussklausur Lineare Algebra",
            descriptionHtml: "<p>Mitzubringen: Studienausweis, Schreibgerät.</p>",
            descriptionPlain: "Mitzubringen: Studienausweis, Schreibgerät.",
            location: "Audimax",
            categories: ["Klausur"],
            start: mockDate(1, hour: 9),
            end: mockDate(1, hour: 11, minute: 30),
            mkdate: mockDate(-60, hour: 9),
            chdate: mockDate(-1, hour: 16)
        )

        static let previewExkursionMehrtaegig = Event(
            id: "preview-exkursion",
            orgId: "preview-nord",
            courseId: nil,
            title: "Exkursion Bremerhaven",
            descriptionHtml: "<p>Treffpunkt 8:00 Hauptbahnhof, Gleis 14.</p>",
            descriptionPlain: "Treffpunkt 8:00 Hauptbahnhof, Gleis 14.",
            location: "Klimahaus Bremerhaven",
            categories: ["Exkursion"],
            start: mockDate(2, hour: 8),
            end: mockDate(4, hour: 18),
            mkdate: mockDate(-60, hour: 9),
            chdate: mockDate(-30, hour: 9)
        )

        static let previewSet: [Event] = [
            .previewVorlesungHeute,
            .previewUebungHeute,
            .previewKlausurMorgen,
            .previewExkursionMehrtaegig
        ]
    }

    // MARK: - Required-state previews – list

    #Preview("Loaded") {
        NavigationStack {
            EventsView(
                state: .loaded(Event.previewSet),
                onSelect: { _ in },
                onRetry: {}
            )
        }
    }

    #Preview("Loading") {
        NavigationStack {
            EventsView(
                state: .loading,
                onSelect: { _ in },
                onRetry: {}
            )
        }
    }

    #Preview("Empty") {
        NavigationStack {
            EventsView(
                state: .loaded([]),
                onSelect: { _ in },
                onRetry: {}
            )
        }
    }

    #Preview("Error") {
        NavigationStack {
            EventsView(
                state: .error("feat.events.error.network"),
                onSelect: { _ in },
                onRetry: {}
            )
        }
    }

    #Preview("Dark") {
        NavigationStack {
            EventsView(
                state: .loaded(Event.previewSet),
                onSelect: { _ in },
                onRetry: {}
            )
        }
        .preferredColorScheme(.dark)
    }

    #Preview("Accessibility XXL") {
        NavigationStack {
            EventsView(
                state: .loaded(Event.previewSet),
                onSelect: { _ in },
                onRetry: {}
            )
        }
        .environment(\.dynamicTypeSize, .accessibility5)
    }

    #Preview("Reduce Motion (simulator setting)") {
        NavigationStack {
            EventsView(
                state: .loaded(Event.previewSet),
                onSelect: { _ in },
                onRetry: {}
            )
        }
    }

    // MARK: - Detail previews

    #Preview("Detail – today, with description") {
        NavigationStack {
            EventDetailView(event: .previewVorlesungHeute)
        }
    }

    #Preview("Detail – exam") {
        NavigationStack {
            EventDetailView(event: .previewKlausurMorgen)
        }
    }

    #Preview("Detail – multi-day") {
        NavigationStack {
            EventDetailView(event: .previewExkursionMehrtaegig)
        }
    }

    #Preview("Detail – Dynamic Type XXL") {
        NavigationStack {
            EventDetailView(event: .previewVorlesungHeute)
        }
        .environment(\.dynamicTypeSize, .accessibility5)
    }

    #Preview("Detail – dark") {
        NavigationStack {
            EventDetailView(event: .previewKlausurMorgen)
        }
        .preferredColorScheme(.dark)
    }

#endif
