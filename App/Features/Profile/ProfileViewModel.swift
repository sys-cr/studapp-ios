//
//  ProfileViewModel.swift
//  App / Features / Profile
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the profile card.
//
//  Load path analogous to ``EventsViewModel``/``CoursesViewModel``:
//    1. Active org from ``SessionStateRepository``
//    2. Cache from ``UserProfileRepository`` (show immediately if
//       available)
//    3. `GET /users/me` via ``JsonApiClient`` ->
//       ``UserProfile/from(resource:orgId:)`` -> upsert
//    4. Reload from the cache
//
//  Single-flight against parallel HTTP pipelines, same pattern as
//  ``EventsViewModel.activeLoadTask``.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the profile card.
enum ProfileViewState: Equatable {
    case loading
    case loaded(UserProfile, organizationTitle: String)
    case error(String)
}

/// View model for ``ProfileCardView``.
@Observable
@MainActor
final class ProfileViewModel {
    var viewState: ProfileViewState = .loading

    private let profileRepository: (any UserProfileRepository)?
    private let factory: JsonApiClientFactory?
    private let sessionRepository: (any SessionStateRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.profile"
    )

    /// Production init with dependency injection.
    init(
        profileRepository: any UserProfileRepository,
        jsonApiClientFactory: JsonApiClientFactory,
        sessionStateRepository: any SessionStateRepository
    ) {
        self.profileRepository = profileRepository
        self.factory = jsonApiClientFactory
        self.sessionRepository = sessionStateRepository
    }

    /// Preview init for previews. ``load()`` is a no-op.
    init(initialState: ProfileViewState) {
        self.viewState = initialState
        self.profileRepository = nil
        self.factory = nil
        self.sessionRepository = nil
    }

    // MARK: - Load path

    private var activeLoadTask: Task<Void, Never>?

    func load() async {
        if let activeLoadTask {
            await activeLoadTask.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        activeLoadTask = task
        await task.value
        activeLoadTask = nil
    }

    private func performLoad() async {
        guard
            let profileRepository,
            let factory,
            let sessionRepository
        else {
            return
        }

        let epoch = SessionEpoch.shared.current
        let session: SessionState?
        do {
            session = try await sessionRepository.loadCurrentSession()
        } catch {
            Self.logger.error(
                "loadCurrentSession failed: \(error.localizedDescription, privacy: .public)"
            )
            self.viewState = .error("feat.profile.error.network")
            return
        }
        guard let session else {
            self.viewState = .error("feat.profile.error.no_session")
            return
        }

        let orgId = session.orgId
        let orgTitle = self.orgTitleFromSession(session)

        // Cache first – gives the UI immediate content if available.
        if let cached = try? await profileRepository.find(forOrgId: orgId) {
            self.viewState = .loaded(cached, organizationTitle: orgTitle)
        }

        do {
            let synced = try await syncFromApi(
                orgId: orgId,
                profileRepository: profileRepository,
                factory: factory,
                epoch: epoch
            )
            await Self.syncStudIpLanguage(session: session, factory: factory, epoch: epoch)
            self.viewState = .loaded(synced, organizationTitle: orgTitle)
        } catch is CancellationError {
            return
        } catch {
            Self.logger.error(
                "Profile sync failed: \(error.localizedDescription, privacy: .public)"
            )
            // If the cache path already delivered content, keep it.
            if case .loaded = self.viewState { return }
            self.viewState = .error("feat.profile.error.network")
        }
    }

    private func syncFromApi(
        orgId: String,
        profileRepository: any UserProfileRepository,
        factory: JsonApiClientFactory,
        epoch: SessionEpoch.Token
    ) async throws -> UserProfile {
        let client = try await factory.make(forOrgId: orgId)
        let document = try await client.fetch(UserMeResource.self, at: "users/me")
        let resource: UserMeResource = try {
            switch document.data {
            case let .single(user): return user
            case let .collection(users):
                guard let first = users.first else {
                    throw JsonApiError(
                        status: -1,
                        code: "no_user",
                        title: "/users/me returned no user resource"
                    )
                }
                return first
            }
        }()
        let profile = UserProfile.from(resource: resource, orgId: orgId)
        try SessionEpoch.shared.check(epoch)
        try await profileRepository.upsert(profile)
        return profile
    }

    /// Stores the language the person uses Stud.IP in, so the optional
    /// setting "App-Sprache folgt Stud.IP" has a value – every sync,
    /// regardless of the setting. Stud.IP's JSON:API does not carry it;
    /// institutions with the app-connect plugin announce a route for it.
    /// Failures keep the last known value.
    private static func syncStudIpLanguage(
        session: SessionState,
        factory: JsonApiClientFactory,
        epoch: SessionEpoch.Token
    ) async {
        guard let organization = session.decodeOrgSnapshot(),
              UserLanguageCapability.isEnabled(for: organization),
              let client = try? await factory.make(forOrgId: session.orgId),
              let language = try? await client.userLanguage(),
              SessionEpoch.shared.isCurrent(epoch)
        else { return }
        AppLanguagePreference.storeStudIpLanguage(language)
    }

    private func orgTitleFromSession(_ session: SessionState) -> String {
        // `SessionState.orgSnapshot` is an archived `Organization`
        // record (see ``SessionState/decodeOrgSnapshot()``); if
        // decoding fails, we return the org slug as a fallback – the
        // UI then shows "dev" instead of an empty string.
        session.decodeOrgSnapshot()?.title ?? session.orgId
    }
}
