//
//  CourseDetailView+Previews.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  SwiftUI `#Preview` scenarios for ``CourseDetailView``. Kept in a
//  separate file so the main view file stays under the 500-line limit.
//
//  Gated by `#if DEBUG`; keeps the file-private typealias and any future
//  helper out of release builds. The `#Preview` macro bodies themselves
//  are already debug-only via macro expansion.
//

#if DEBUG

    import StudIpCore
    import SwiftUI

    // MARK: - Previews

    /// Local alias – the app target has its own preview `Course` struct
    /// (`App/Features/Courses/Course.swift`) which wins in an unqualified
    /// `Course` lookup. The previews need the real domain form from
    /// `StudIpCore`; a file-local alias makes that explicit and independent
    /// of the module-namespace syntax (which does not resolve reliably in
    /// SPM-via-Xcode).
    private typealias DomainCourse = StudIpCore.Course

    #Preview("Loaded – empty widgets") {
        let course = DomainCourse(
            id: "preview-1",
            orgId: "nord",
            semesterId: "ss26",
            title: "Diskrete Mathematik I",
            subtitle: "Methoden und Werkzeuge",
            number: "INF26.042",
            descriptionHtml: "",
            descriptionPlain: "Klassische Themen der diskreten Mathematik mit Anwendungen in der Informatik.",
            location: "HS 1",
            courseType: 1,
            colorGroup: 5
        )
        let semester = Semester(
            id: "ss26",
            orgId: "nord",
            title: "Sommersemester 2026",
            token: "SoSe26",
            start: Date(),
            end: Date(),
            startOfLectures: Date(),
            endOfLectures: Date(),
            visible: true,
            isCurrent: true
        )
        let vm = CourseDetailViewModel(
            courseId: course.id,
            initialState: .loaded(course, semester)
        )
        NavigationStack {
            CourseDetailView(viewModel: vm)
        }
    }

    #Preview("Loaded – with widgets") {
        let course = DomainCourse(
            id: "preview-2",
            orgId: "nord",
            semesterId: "ss26",
            title: "Diskrete Mathematik I",
            subtitle: "Methoden und Werkzeuge",
            number: "INF26.042",
            descriptionHtml: "",
            descriptionPlain: "Klassische Themen der diskreten Mathematik mit Anwendungen in der Informatik.",
            location: "HS 1",
            courseType: 1,
            colorGroup: 5
        )
        let semester = Semester(
            id: "ss26",
            orgId: "nord",
            title: "Sommersemester 2026",
            token: "SoSe26",
            start: Date(),
            end: Date(),
            startOfLectures: Date(),
            endOfLectures: Date(),
            visible: true,
            isCurrent: true
        )
        let now = Date()
        let cal = Calendar.current
        let events: [Event] = (1 ... 3).map { offset in
            let start = cal.date(byAdding: .day, value: offset, to: now) ?? now
            let end = cal.date(byAdding: .hour, value: 2, to: start) ?? start
            return Event(
                id: "ev-\(offset)",
                orgId: "nord",
                courseId: course.id,
                title: "Übungstermin \(offset)",
                location: "HS \(offset)",
                start: start,
                end: end,
                mkdate: now,
                chdate: now
            )
        }
        let folders: [Folder] = [
            Folder(
                id: "f-1",
                orgId: "nord",
                rangeId: course.id,
                rangeType: "courses",
                folderType: "StandardFolder",
                name: "Allgemein",
                mkdate: now,
                chdate: now
            ),
            Folder(
                id: "f-2",
                orgId: "nord",
                rangeId: course.id,
                rangeType: "courses",
                folderType: "StandardFolder",
                name: "Material",
                mkdate: now,
                chdate: now
            ),
            Folder(
                id: "f-3",
                orgId: "nord",
                rangeId: course.id,
                rangeType: "courses",
                folderType: "StandardFolder",
                name: "Aufgaben",
                isReadable: false,
                mkdate: now,
                chdate: now
            )
        ]
        let vm = CourseDetailViewModel(
            courseId: course.id,
            initialState: .loaded(course, semester),
            upcomingEvents: events,
            rootFolders: folders
        )
        NavigationStack {
            CourseDetailView(
                viewModel: vm,
                onOpenCourseFiles: { _ in },
                onOpenDescription: { _, _ in },
                onOpenCourseSchedulePlan: { _, _ in }
            )
        }
    }

    #Preview("Loading") {
        let vm = CourseDetailViewModel(courseId: "x", initialState: .loading)
        return NavigationStack {
            CourseDetailView(viewModel: vm)
        }
    }

    #Preview("Not found") {
        let vm = CourseDetailViewModel(courseId: "x", initialState: .notFound)
        return NavigationStack {
            CourseDetailView(viewModel: vm)
        }
    }

    #Preview("Error") {
        let vm = CourseDetailViewModel(
            courseId: "x",
            initialState: .error("feat.courses.detail.error.network")
        )
        return NavigationStack {
            CourseDetailView(viewModel: vm)
        }
    }

#endif
