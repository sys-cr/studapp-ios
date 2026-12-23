//
//  CoursesTab.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tab wrapper for the course list.
//
//  Lazy-init wrapper analogous to ``ScheduleTab``. Constructs the
//  ``CoursesViewModel`` only on the first `task` run because the
//  production init needs repository and factory references and must
//  not be created at render time of a `#Preview`.
//
//  The `coursesPath` lives in ``MainTabView`` (parent) because other
//  tabs need to be able to write into it on cross-tab jumps
//  (schedule → course detail).
//

import StudIpUI
import SwiftUI

struct CoursesTab: View {
    let dependencies: AppDependencies
    @Binding var coursesVM: CoursesViewModel?
    @Binding var path: [CoursesNavTarget]
    /// Host course pictures may come from (the Stud.IP instance).
    let pictureHost: String

    var body: some View {
        Group {
            if let coursesVM {
                CoursesRootView(
                    viewModel: coursesVM,
                    path: self.$path,
                    dependencies: self.dependencies,
                    pictureHost: self.pictureHost
                )
            } else {
                Color(UIColor.systemBackground).ignoresSafeArea()
            }
        }
        .task {
            if self.coursesVM == nil {
                self.coursesVM = CoursesViewModel(
                    courseRepository: self.dependencies.courseRepository,
                    semesterRepository: self.dependencies.semesterRepository,
                    jsonApiClientFactory: self.dependencies.jsonApiClientFactory,
                    sessionStateRepository: self.dependencies.sessionStateRepository
                )
            }
        }
    }
}
