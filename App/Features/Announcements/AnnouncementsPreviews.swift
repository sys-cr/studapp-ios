//
//  AnnouncementsPreviews.swift
//  App / Features / Announcements
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Preview stack.
//
//  Required states: empty / loading / loaded / error / dark /
//  dynamicTypeXXL / reduceMotion.
//
//  Reduce-motion view is read-only in the EnvironmentValue (analogous to
//  CoursesPreviews): required marker as a loaded variant with comment.
//
//  Gated by `#if DEBUG`; the `extension Announcement` static mock
//  instances would otherwise be linked into release builds.
//

#if DEBUG

    import StudIpCore
    import StudIpUI
    import SwiftUI

    // Long literal preview prose (Stud.IP-style announcement bodies). The
    // file is DEBUG-only mock data, not production logic.
    // swiftlint:disable line_length

    // MARK: - Mock data

    extension Announcement {
        static let previewKlausurplan = Announcement(
            id: "preview-klausur",
            orgId: "preview-nord",
            seminarId: "course-informatik-1",
            topic: "Klausurplan veröffentlicht",
            bodyHtml: "<p>Der Klausurplan ist nun online unter <a href=\"https://studip.example.org/\">Stud.IP</a>.</p>",
            bodyPlain: "Der Klausurplan ist nun online unter Stud.IP .",
            mkdate: Date(timeIntervalSinceNow: -3_600),
            chdate: Date(timeIntervalSinceNow: -1_800),
            expire: nil
        )

        static let previewVorlesungEntfaellt = Announcement(
            id: "preview-vorlesung",
            orgId: "preview-nord",
            seminarId: "course-informatik-1",
            topic: "Vorlesung am Freitag entfällt",
            bodyHtml: "<p>Krankheitsbedingt entfällt die Vorlesung am 10.05.</p>",
            bodyPlain: "Krankheitsbedingt entfällt die Vorlesung am 10.05.",
            mkdate: Date(timeIntervalSinceNow: -86_400),
            chdate: Date(timeIntervalSinceNow: -82_800),
            expire: Date(timeIntervalSinceNow: 86_400 * 7)
        )

        static let previewLangerBody = Announcement(
            id: "preview-langer-body",
            orgId: "preview-nord",
            seminarId: nil,
            topic: "Wichtige Hinweise zur Studienorganisation und zum Anmeldezeitraum für das nächste Wintersemester",
            bodyHtml: "<p>Liebe Studierende, der Anmeldezeitraum für das Wintersemester 2026/27 beginnt am 1. Juni und endet am 30. September. Bitte beachten Sie die zusätzlichen Fristen für anmelderelevante Module sowie die separate Frist für die Wahl der Schwerpunktbereiche.</p>",
            bodyPlain: "Liebe Studierende, der Anmeldezeitraum für das Wintersemester 2026/27 beginnt am 1. Juni und endet am 30. September. Bitte beachten Sie die zusätzlichen Fristen für anmelderelevante Module sowie die separate Frist für die Wahl der Schwerpunktbereiche.",
            mkdate: Date(timeIntervalSinceNow: -86_400 * 3),
            chdate: Date(timeIntervalSinceNow: -86_400 * 2),
            expire: Date(timeIntervalSinceNow: -3_600) // already expired – stress test
        )

        static let previewSet: [Announcement] = [
            .previewKlausurplan,
            .previewVorlesungEntfaellt,
            .previewLangerBody
        ]
    }

    // MARK: - Required-state previews – list

    #Preview("Loaded") {
        NavigationStack {
            AnnouncementsView(
                state: .loaded(Announcement.previewSet),
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                courseTitles: [:],
                isRead: { _ in false }
            )
        }
    }

    #Preview("Loading") {
        NavigationStack {
            AnnouncementsView(
                state: .loading,
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                courseTitles: [:],
                isRead: { _ in false }
            )
        }
    }

    #Preview("Empty") {
        NavigationStack {
            AnnouncementsView(
                state: .loaded([]),
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                courseTitles: [:],
                isRead: { _ in false }
            )
        }
    }

    #Preview("Error") {
        NavigationStack {
            AnnouncementsView(
                state: .error("feat.announcements.error.network"),
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                courseTitles: [:],
                isRead: { _ in false }
            )
        }
    }

    #Preview("Dark") {
        NavigationStack {
            AnnouncementsView(
                state: .loaded(Announcement.previewSet),
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                courseTitles: [:],
                isRead: { _ in false }
            )
        }
        .preferredColorScheme(.dark)
    }

    #Preview("Accessibility XXL") {
        NavigationStack {
            AnnouncementsView(
                state: .loaded(Announcement.previewSet),
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                courseTitles: [:],
                isRead: { _ in false }
            )
        }
        .environment(\.dynamicTypeSize, .accessibility5)
    }

    #Preview("Reduce Motion (simulator setting)") {
        NavigationStack {
            AnnouncementsView(
                state: .loaded(Announcement.previewSet),
                searchText: .constant(""),
                onSelect: { _ in },
                onRetry: {},
                courseTitles: [:],
                isRead: { _ in false }
            )
        }
    }

    // MARK: - Detail previews (stress tests)

    #Preview("Detail – Standard") {
        NavigationStack {
            AnnouncementDetailView(announcement: .previewKlausurplan)
        }
    }

    #Preview("Detail – with expiry date") {
        NavigationStack {
            AnnouncementDetailView(announcement: .previewVorlesungEntfaellt)
        }
    }

    #Preview("Detail – expired + long body") {
        NavigationStack {
            AnnouncementDetailView(announcement: .previewLangerBody)
        }
    }

    #Preview("Detail – Dynamic Type XXL") {
        NavigationStack {
            AnnouncementDetailView(announcement: .previewKlausurplan)
        }
        .environment(\.dynamicTypeSize, .accessibility5)
    }

    #Preview("Detail – Dark") {
        NavigationStack {
            AnnouncementDetailView(announcement: .previewVorlesungEntfaellt)
        }
        .preferredColorScheme(.dark)
    }

    // swiftlint:enable line_length

#endif
