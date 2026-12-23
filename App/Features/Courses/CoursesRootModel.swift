//
//  CoursesRootModel.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Session-derived state of the courses tab root: the user's global role
//  (hides the catalogue for lecturers), whether the site offers the
//  catalogue at all (`courseCatalogue` in the discovery), and the
//  catalogue view model with its data providers.
//

import Foundation
import StudIpCore
import StudIpPlatform

@Observable
@MainActor
final class CoursesRootModel {
    /// "Verzeichnis" view model. Lives on the root so its search text and
    /// chosen semester survive a segment switch.
    let catalogueViewModel = CourseCatalogueViewModel()

    /// Global role from the session. `nil` while loading or on failure.
    private(set) var currentRole: GlobalRole?

    /// Whether the site offers the catalogue. `true` until the organisation
    /// is read, and for a site that does not switch it off.
    private(set) var isCatalogueAvailable = true

    /// Whether the course list leads to the forums of all courses: not where
    /// the site switched the forum off, nor before Stud.IP 6.1, where the app
    /// cannot read any. `false` until the organisation is read.
    private(set) var isForumOverviewAvailable = false

    private let loadCurrentRole: () async -> GlobalRole?
    private let organizationProvider: @MainActor () async -> Organization?
    private let clientProvider: @MainActor (String) async throws -> JsonApiClient
    private let orgIdProvider: @MainActor () async -> String?
    private let webRootProvider: @MainActor () async -> URL?

    init(
        loadCurrentRole: @escaping () async -> GlobalRole?,
        clientProvider: @escaping @MainActor (String) async throws -> JsonApiClient,
        orgIdProvider: @escaping @MainActor () async -> String?,
        webRootProvider: @escaping @MainActor () async -> URL?,
        organizationProvider: @escaping @MainActor () async -> Organization? = { nil }
    ) {
        self.loadCurrentRole = loadCurrentRole
        self.organizationProvider = organizationProvider
        self.clientProvider = clientProvider
        self.orgIdProvider = orgIdProvider
        self.webRootProvider = webRootProvider
    }

    convenience init(dependencies: AppDependencies) {
        let sessions = dependencies.sessionStateRepository
        let profiles = dependencies.userProfileRepository
        let factory = dependencies.jsonApiClientFactory
        self.init(
            loadCurrentRole: {
                guard
                    let session = try? await sessions.loadCurrentSession(),
                    let profile = try? await profiles.find(forOrgId: session.orgId)
                else { return nil }
                return profile.role
            },
            clientProvider: { orgId in try await factory.make(forOrgId: orgId) },
            orgIdProvider: { await (try? sessions.loadCurrentSession())?.orgId },
            // Stud.IP-web course deeplinks: prefer the dedicated Stud.IP web
            // root, fall back to `webHomeUrl` for older org records.
            webRootProvider: {
                await (try? sessions.loadCurrentSession())?
                    .decodeOrgSnapshot()?
                    .studIpWebRoot
            },
            organizationProvider: {
                await (try? sessions.loadCurrentSession())?.decodeOrgSnapshot()
            }
        )
    }

    /// The segmented picker stays visible unless the user is confirmed as
    /// `dozent` or the site switched the catalogue off. A failed role load
    /// keeps it visible – the catalogue is purely additive.
    var showsViewModePicker: Bool {
        self.currentRole != .dozent && self.isCatalogueAvailable
    }

    /// The view mode to show for `selected`: the catalogue only while the
    /// picker offers it, so a catalogue chosen before the role or the site's
    /// features were read does not stay on screen.
    func effectiveViewMode(_ selected: CoursesViewMode) -> CoursesViewMode {
        self.showsViewModePicker ? selected : .enrolled
    }

    /// The course's forum on the Stud.IP website.
    func webForumURL(courseId: String) async -> URL? {
        guard let organization = await self.organizationProvider(), let root = organization.studIpWebRoot else {
            return nil
        }
        return ForumWebPage.url(courseId: courseId, below: root, studipVersion: organization.studipVersion)
    }

    /// Loads the global role. Errors leave the previous value untouched.
    func loadRole() async {
        guard let role = await self.loadCurrentRole() else { return }
        self.currentRole = role
    }

    /// Reads from the signed-in organisation whether the site offers the
    /// catalogue and forums the app can read. Without an organisation the
    /// previous values stay.
    func loadAvailability() async {
        guard let organization = await self.organizationProvider() else { return }
        self.isCatalogueAvailable = CourseCatalogueCapability.isAvailable(for: organization)
        self.isForumOverviewAvailable = organization.switchedOffFeatures.contains("forum") == false
            && ForumWebPage.hasRedesignedForum(organization.studipVersion)
    }

    /// Wires the catalogue providers and the current semester list. Safe to
    /// call with an empty list; the browse tree does not need semesters.
    func bootstrapCatalogue(with semesters: [Semester]) {
        self.catalogueViewModel.bootstrap(
            semesters: semesters,
            clientProvider: self.clientProvider,
            orgIdProvider: self.orgIdProvider,
            webHomeUrlProvider: self.webRootProvider
        )
    }
}
