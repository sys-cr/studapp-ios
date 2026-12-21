//
//  CoursesPreviews.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Preview stack for ``CoursesView``.
//
//  Required states:
//  empty / loading / loaded / error / dark / dynamicTypeXXL / reduceMotion.
//
//  Reduce-Motion note: the EnvironmentValue `accessibilityReduceMotion` is
//  read-only in the current iOS SDK – we cannot override it via #Preview.
//  The view is instead verified via the simulator accessibility settings
//  and a manual VoiceOver pass (same convention as the other feature
//  previews). To document the required state anyway and make it
//  accessible to snapshot tooling, we keep the reduce-motion variant as
//  a #Preview with a marker comment.
//
//  Gated by `#if DEBUG`; the mock data extensions and the file-private
//  helper would otherwise be linked into release builds (the `#Preview`
//  macro bodies themselves are already debug-only via macro expansion).
//

#if DEBUG

    import StudIpCore
    import StudIpUI
    import SwiftUI

    // MARK: - Mock data

    extension CourseListItem {
        /// Three deterministic example courses for the previews.
        static let previewInformatik1 = CourseListItem(
            id: "course-informatik-1",
            title: "Informatik 1 – Einführung in die Programmierung",
            lecturers: "Prof. Dr. M. Heuermann",
            semesterLabel: "Sommersemester 2026",
            unreadAnnouncementCount: 3,
            monogram: "I1",
            colorGroup: 0
        )

        static let previewLineareAlgebra = CourseListItem(
            id: "course-lineare-algebra",
            title: "Lineare Algebra für Informatiker:innen",
            lecturers: "Dr. T. Brandes, Dr. K. Sommer",
            semesterLabel: "Sommersemester 2026",
            unreadAnnouncementCount: 0,
            monogram: "LA",
            colorGroup: 5
        )

        static let previewSoftwareArchitektur = CourseListItem(
            id: "course-software-architektur",
            title: "Software-Architektur (Master)",
            lecturers: "Prof. Dr. R. Kutzner",
            semesterLabel: "Sommersemester 2026",
            unreadAnnouncementCount: 12,
            monogram: "SA",
            colorGroup: 6
        )

        static let previewSet: [CourseListItem] = [
            .previewInformatik1,
            .previewLineareAlgebra,
            .previewSoftwareArchitektur
        ]
    }

    /// Three demo semesters for the picker preview.
    private let previewSemesters: [Semester] = [
        Semester(
            id: "ss25",
            orgId: "nord",
            title: "Sommersemester 2025",
            token: "SoSe25",
            start: Date(timeIntervalSince1970: 1_743_458_400),
            end: Date(timeIntervalSince1970: 1_759_269_599),
            startOfLectures: Date(timeIntervalSince1970: 1_744_588_800),
            endOfLectures: Date(timeIntervalSince1970: 1_752_966_399),
            visible: true,
            isCurrent: false
        ),
        Semester(
            id: "ws25",
            orgId: "nord",
            title: "Wintersemester 2025/26",
            token: "WiSe25/26",
            start: Date(timeIntervalSince1970: 1_759_276_800),
            end: Date(timeIntervalSince1970: 1_774_915_200),
            startOfLectures: Date(timeIntervalSince1970: 1_760_400_000),
            endOfLectures: Date(timeIntervalSince1970: 1_771_545_600),
            visible: true,
            isCurrent: false
        ),
        Semester(
            id: "ss26",
            orgId: "nord",
            title: "Sommersemester 2026",
            token: "SoSe26",
            start: Date(timeIntervalSince1970: 1_775_001_600),
            end: Date(timeIntervalSince1970: 1_790_726_400),
            startOfLectures: Date(timeIntervalSince1970: 1_775_520_000),
            endOfLectures: Date(timeIntervalSince1970: 1_784_419_200),
            visible: true,
            isCurrent: true
        )
    ]

    // MARK: - Helper

    private func makeCoursesPreview(
        state: CoursesViewState,
        semesters: [Semester] = previewSemesters,
        selectedSemesterId: String? = "ss26"
    ) -> some View {
        NavigationStack {
            CoursesView(
                state: state,
                searchText: .constant(""),
                semesters: semesters,
                selectedSemesterId: selectedSemesterId,
                onSelect: { _ in },
                onSelectSemester: { _ in },
                onRetry: {}
            )
        }
    }

    // MARK: - Required state previews

    #Preview("Loaded") {
        makeCoursesPreview(state: .loaded(CourseListItem.previewSet))
    }

    #Preview("Loading") {
        makeCoursesPreview(state: .loading)
    }

    #Preview("Empty") {
        makeCoursesPreview(state: .loaded([]))
    }

    #Preview("Empty (no semesters)") {
        makeCoursesPreview(
            state: .loaded([]),
            semesters: [],
            selectedSemesterId: nil
        )
    }

    #Preview("Error") {
        makeCoursesPreview(state: .error("feat.courses.error.network"))
    }

    #Preview("Dark") {
        makeCoursesPreview(state: .loaded(CourseListItem.previewSet))
            .preferredColorScheme(.dark)
    }

    #Preview("Accessibility XXL") {
        makeCoursesPreview(state: .loaded(CourseListItem.previewSet))
            .environment(\.dynamicTypeSize, .accessibility5)
    }

    // Reduce-Motion view: documented via simulator accessibility settings
    // (see file header). Marker kept as an additional loaded variant so
    // snapshot tooling can pick up the required state by ID.
    #Preview("Reduce Motion (Simulator-Setting)") {
        makeCoursesPreview(state: .loaded(CourseListItem.previewSet))
    }

#endif
