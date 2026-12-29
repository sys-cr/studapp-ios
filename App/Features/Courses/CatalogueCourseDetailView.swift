//
//  CatalogueCourseDetailView.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Read-only push detail for a catalogue search/browse result. The
//  user is not (yet) enrolled in the course; the view surfaces the
//  publicly readable attributes – title, subtitle, course number,
//  description, study-area breadcrumb – and a prominent
//  "Open in Stud.IP" button that drops them straight into the
//  Stud.IP-Web enrolment flow.
//
//  Why a dedicated view (and not the enrolled `CourseDetailView`):
//  enrolled detail loads events, announcements, files, all of which
//  the catalogue user is unauthorised to fetch – `canIndexCourses`
//  on the catalogue endpoint is broader than the per-course
//  authority. A separate light-weight view keeps the screen
//  bounded to truly public data and avoids 403 noise.
//

import Observation
import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Push detail for a catalogue entry. Owns the view-model
/// internally – caller passes the course-id only.
struct CatalogueCourseDetailView: View {
    let courseId: String
    let dependencies: AppDependencies

    @State private var viewModel = CatalogueCourseDetailViewModel()
    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin
    /// The enrolment runs in Stud.IP, in the browser. Coming back is the
    /// moment to ask whether it worked – before the background refresh
    /// gets to it a day later.
    @Environment(\.scenePhase) private var scenePhase
    /// Whether the app was left while this page was open, which is what the
    /// trip to the browser does. With the browser beside the app the scene
    /// may only turn inactive, so any phase but active counts.
    @State private var hasLeftApp = false
    /// `studAppMainNavBar` on the parent (`CoursesRootView`) hides
    /// the system NavigationBar, so the system back chevron never
    /// appears on this push. The custom back-button in the leading
    /// slot has to do its own work via `dismiss()`; an empty closure
    /// would trap the user on the detail screen.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StudAppContent(
            title: self.titleKey,
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courses.catalogue.detail.back.title",
                    a11yLabel: "feat.courses.catalogue.detail.back.a11y_label",
                    action: { self.dismiss() }
                )
            }
        ) {
            switch self.viewModel.state {
            case .loading:
                StudAppLoadingIndicator(
                    title: "feat.courses.catalogue.detail.loading.title",
                    a11yLabel: "feat.courses.catalogue.detail.loading.a11y_label"
                )
            case let .loaded(snapshot):
                self.loadedContent(snapshot: snapshot)
            case .notFound:
                StudAppEmptyState(
                    systemImage: "questionmark.folder",
                    title: "feat.courses.detail.notfound.title",
                    description: "feat.courses.catalogue.detail.notfound.description"
                )
            case let .error(messageKey):
                StudAppErrorState(
                    title: "feat.courses.catalogue.detail.error.title",
                    message: LocalizedStringResource(String.LocalizationValue(messageKey)),
                    retry: .init("feat.courses.catalogue.detail.retry") {
                        await self.viewModel.load(
                            courseId: self.courseId,
                            dependencies: self.dependencies
                        )
                    }
                )
            }
        }
        .task {
            await self.viewModel.load(courseId: self.courseId, dependencies: self.dependencies)
        }
        .task(id: self.scenePhase) {
            guard self.scenePhase == .active else {
                self.hasLeftApp = true
                return
            }
            await self.viewModel.refreshMembership(
                courseId: self.courseId,
                force: self.hasLeftApp,
                dependencies: self.dependencies
            )
        }
    }

    private var titleKey: LocalizedStringResource {
        "feat.courses.catalogue.detail.title"
    }

    // MARK: - Loaded content

    private func loadedContent(snapshot: CatalogueCourseSnapshot) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            self.heroCard(snapshot: snapshot)
            if self.viewModel.isMember {
                self.memberNote
            } else if let url = snapshot.webDetailUrl {
                self.openInStudIpButton(url: url, courseTitle: snapshot.displayTitle)
            }
            if snapshot.descriptionPlain.isNotEmpty {
                self.descriptionCard(text: snapshot.descriptionPlain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heroCard(snapshot: CatalogueCourseSnapshot) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(verbatim: snapshot.displayTitle)
                .font(StudAppFont.lato(size: 22, weight: .bold))
                .foregroundStyle(.primary)
                .lineLimit(4)
                .accessibilityAddTraits(.isHeader)
            if let subtitle = snapshot.subtitle, subtitle.isNotEmpty {
                Text(verbatim: subtitle)
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .lineLimit(3)
            }
            // Number + semester pinned to a single metadata line so
            // the user can tell at a glance which run of the course
            // they're looking at – the catalogue filter is per
            // semester but that constraint isn't otherwise visible
            // on this screen.
            HStack(spacing: Spacing.s) {
                if let number = snapshot.courseNumber, number.isNotEmpty {
                    Label {
                        Text(verbatim: number)
                    } icon: {
                        Image(systemName: "number")
                    }
                    .labelStyle(.titleAndIcon)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                }
                if let semester = snapshot.semesterTitle {
                    Label {
                        Text(verbatim: semester)
                    } icon: {
                        Image(systemName: "calendar")
                    }
                    .labelStyle(.titleAndIcon)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.l)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(StudAppColor.backgroundSecondary)
        )
    }

    /// Shown instead of the button once the person is a member – the
    /// enrolment is settled, in Stud.IP, and the course is in their list.
    private var memberNote: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "checkmark.circle.fill")
                .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                .foregroundStyle(StudAppColor.brand)
                .accessibilityHidden(true)
            Text("feat.courses.catalogue.detail.member")
                .font(StudAppFont.body.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.l)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(StudAppColor.backgroundSecondary)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("catalogue.detail.member")
    }

    private func openInStudIpButton(url: URL, courseTitle: String) -> some View {
        Button {
            // Noted before the browser opens: whatever the enrolment
            // procedure decides, from here on the background refresh
            // watches for the place.
            self.viewModel.follow(courseTitle: courseTitle, dependencies: self.dependencies)
            OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)(url)
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "arrow.up.right.square")
                    .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                    .accessibilityHidden(true)
                Text("feat.courses.catalogue.detail.open_in_studip")
                    .font(StudAppFont.body.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
            .background(StudAppColor.brand, in: RoundedRectangle(cornerRadius: Radius.button))
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("feat.courses.catalogue.detail.open_in_studip.a11y_hint"))
        .accessibilityIdentifier("catalogue.detail.open_in_studip")
    }

    private func descriptionCard(text: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("feat.courses.catalogue.detail.description.title")
                .font(StudAppFont.footnote.weight(.semibold))
                .foregroundStyle(StudAppColor.textSecondary)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: text)
                .font(StudAppFont.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.l)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(StudAppColor.backgroundSecondary)
        )
    }
}

// MARK: - View model

@Observable
@MainActor
final class CatalogueCourseDetailViewModel {
    enum State: Equatable {
        case loading
        case loaded(CatalogueCourseSnapshot)
        /// The course is gone or closed to the person: asking again would
        /// not change the answer.
        case notFound
        case error(messageKey: String)
    }

    private(set) var state: State = .loading

    /// Whether the person already takes part. `false` until a membership
    /// read says otherwise – a failed read never claims a membership.
    private(set) var isMember = false

    /// Org of the loaded course; known once ``load(courseId:dependencies:)``
    /// found a session.
    private var orgId: String?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses.catalogue.detail"
    )

    /// Fetches the course detail and (best-effort) the study-area
    /// breadcrumb. The breadcrumb is a nice-to-have – if the
    /// endpoint refuses (403 / 404 / older Stud.IP), the detail
    /// still renders without it instead of failing the whole load.
    func load(courseId: String, dependencies: AppDependencies) async {
        self.state = .loading
        guard
            let session = try? await dependencies.sessionStateRepository.loadCurrentSession()
        else {
            self.state = .error(messageKey: "feat.courses.catalogue.detail.error.no_session")
            return
        }
        self.orgId = session.orgId

        let client: JsonApiClient
        do {
            client = try await dependencies.jsonApiClientFactory.make(forOrgId: session.orgId)
        } catch {
            Self.logger
                .error(
                    "catalogue detail: client provider failed: \(String(describing: error), privacy: .private(mask: .hash))"
                )
            self.state = .error(messageKey: "feat.courses.catalogue.detail.error.network")
            return
        }

        let courseResource: CourseResource
        do {
            let document = try await client.fetch(CourseResource.self, at: "courses/\(courseId)")
            guard case let .single(resource) = document.data else {
                self.state = .error(messageKey: "feat.courses.catalogue.detail.error.network")
                return
            }
            courseResource = resource
        } catch let error as JsonApiError where error.status == 404 || error.status == 403 {
            self.state = .notFound
            return
        } catch {
            Self.logger
                .error(
                    "catalogue detail: course fetch failed: \(String(describing: error), privacy: .private(mask: .hash))"
                )
            self.state = .error(messageKey: "feat.courses.catalogue.detail.error.network")
            return
        }

        // Best-effort: resolve the start-semester relationship to a
        // human-readable title. Stud.IP exposes `start-semester` as
        // a course relationship; the dedicated `/courses/{id}/study-
        // areas` route is *not* registered (verified live – HTTP
        // 404), so the catalogue breadcrumb stays implicit through
        // the browse stack the user used to get here.
        var semesterTitle: String?
        if let semesterId = courseResource.startSemesterId, semesterId.isEmpty == false {
            do {
                let semDoc = try await client.fetch(
                    SemesterResource.self,
                    at: "semesters/\(semesterId)"
                )
                if case let .single(sem) = semDoc.data {
                    semesterTitle = sem.title
                }
            } catch {
                Self.logger
                    .info(
                        "catalogue detail: semester fetch skipped: \(String(describing: error), privacy: .private(mask: .hash))"
                    )
            }
        }

        // Stud.IP-web course-detail deeplink: prefer the dedicated Stud.IP web
        // root, fall back to `webHomeUrl` for older org records.
        let webHome = session.decodeOrgSnapshot()?.studIpWebRoot
        self.state = .loaded(CatalogueCourseSnapshot(
            resource: courseResource,
            semesterTitle: semesterTitle,
            webHomeUrl: webHome
        ))
    }

    /// Follows the enrolment from now on: the person is about to leave
    /// for the Stud.IP web page, where a waiting list or a draw may keep
    /// them for days.
    func follow(courseTitle: String, dependencies: AppDependencies) {
        guard let orgId, let courseId = self.courseIdOfLoadedCourse else { return }
        dependencies.pendingEnrolmentStore.add(
            courseId: courseId,
            courseTitle: courseTitle,
            forOrgId: orgId
        )
    }

    /// Reads whether the person is a member by now – on opening the page
    /// and on coming back from the browser. A membership ends the
    /// following; a failed read changes nothing and leaves the course to
    /// the background refresh.
    ///
    /// - Parameters:
    ///   - courseId: the course on the page.
    ///   - force: `true` asks the server even while the shared copy of the
    ///       memberships is fresh; it cannot know a new enrolment.
    ///   - dependencies: the services of the session.
    func refreshMembership(courseId: String, force: Bool = false, dependencies: AppDependencies) async {
        // The scene can come back before the course finished loading, so
        // the org may not be known from `load` yet.
        var resolvedOrgId = self.orgId
        if resolvedOrgId == nil {
            resolvedOrgId = try? await dependencies.sessionStateRepository
                .loadCurrentSession()?.orgId
        }
        guard let orgId = resolvedOrgId else { return }
        self.orgId = orgId
        guard let client = try? await dependencies.jsonApiClientFactory.make(forOrgId: orgId),
              let memberships = try? await client.ownCourseMemberships(force: force)
        else {
            Self.logger.info("catalogue detail: membership unknown, kept as not a member.")
            return
        }
        let isMember = memberships.contains {
            OwnCourseMembershipIndex.courseId(fromMembershipId: $0.id) == courseId
        }
        self.isMember = isMember
        if isMember {
            dependencies.pendingEnrolmentStore.remove(courseId: courseId, forOrgId: orgId)
        }
    }

    /// Id of the course the state carries, `nil` while it is loading.
    private var courseIdOfLoadedCourse: String? {
        guard case let .loaded(snapshot) = self.state else { return nil }
        return snapshot.id
    }
}

// MARK: - Snapshot

/// Render-ready view-model output. Mirrors the catalogue-row
/// `CourseCatalogueResult` shape but adds the description and the
/// start-semester title fetched from the relationship.
struct CatalogueCourseSnapshot: Equatable {
    let id: String
    let displayTitle: String
    let subtitle: String?
    let courseNumber: String?
    let descriptionPlain: String
    /// Display name of the course's start-semester, e.g.
    /// `"Wintersemester 2026/27"`. `nil` when the relationship
    /// fetch failed or the course has no semester (rare – usually
    /// an admin-misconfigured row).
    let semesterTitle: String?
    let webDetailUrl: URL?

    init(
        resource: CourseResource,
        semesterTitle: String?,
        webHomeUrl: URL?
    ) {
        self.id = resource.id
        self.displayTitle = EventTitleCleaner.clean(resource.title)
        self.subtitle = resource.subtitle?.isNotEmpty == true ? resource.subtitle : nil
        self.courseNumber = resource.courseNumber
        self.descriptionPlain = resource.description?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.semesterTitle = semesterTitle
        if let webHomeUrl,
           var components = URLComponents(
               url: webHomeUrl.appendingPathComponent("dispatch.php/course/details"),
               resolvingAgainstBaseURL: false
           ) {
            components.queryItems = [URLQueryItem(name: "sem_id", value: resource.id)]
            self.webDetailUrl = components.url
        } else {
            self.webDetailUrl = nil
        }
    }
}

private extension String? {
    var isNotEmpty: Bool {
        self?.isEmpty == false
    }
}
