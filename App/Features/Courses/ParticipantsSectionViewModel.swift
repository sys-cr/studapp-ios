//
//  ParticipantsSectionViewModel.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State behind the lecturer-only participant section in the course
//  detail: the per-course role gate, the roster load and the two
//  composers (single recipient, round mail).
//

import OSLog
import StudIpCore
import StudIpPlatform

@Observable
@MainActor
final class ParticipantsSectionViewModel {
    /// Course membership as far as the role gate needs it.
    struct Membership: Equatable {
        /// JSON:API id `"<courseId>_<userId>"`.
        let id: String
        /// Stud.IP course role (`dozent`, `tutor`, `autor`, `user`).
        let permission: String
    }

    /// Data access, injected so the gate and load logic stay testable.
    struct Loaders {
        var currentOrgId: () async -> String?
        var courseTitle: (_ courseId: String, _ orgId: String) async -> String?
        /// All memberships of the current user, every page collected.
        var memberships: (_ orgId: String) async throws -> [Membership]
        var members: (_ courseId: String, _ orgId: String) async throws -> [CourseMember]
    }

    /// Builds the composers the section presents.
    struct ComposerFactory {
        var contact: (UserSummary) -> MessageComposerViewModel
        var massMail: (_ courseId: String, _ courseTitle: String, _ orgId: String) -> LecturerComposerViewModel
    }

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses.participants"
    )

    let courseId: String

    private(set) var roleResolved = false
    private(set) var isLecturer = false
    /// Error text key when the role could not be determined; without it the
    /// page would stay blank. `nil` otherwise.
    private(set) var failureKey: String?
    private(set) var sectionState: ParticipantsSectionState = .loading
    private(set) var orgId = ""
    private(set) var courseTitle = ""

    /// Open single-recipient composer; `nil` = closed.
    var contactComposer: MessageComposerViewModel?
    /// Open round-mail composer; `nil` = closed.
    var massMailComposer: LecturerComposerViewModel?

    private let loaders: Loaders
    private let composers: ComposerFactory

    init(courseId: String, loaders: Loaders, composers: ComposerFactory) {
        self.courseId = courseId
        self.loaders = loaders
        self.composers = composers
    }

    /// The section renders only for dozent / tutor of this course. The
    /// server stays the real authority: the roster endpoint only answers
    /// authorized users.
    var showsSection: Bool {
        self.roleResolved && self.isLecturer
    }

    // MARK: - Load

    func load() async {
        Self.logger.info("participants load begin – courseId=\(self.courseId, privacy: .private(mask: .hash))")
        // Everything below is org-scoped.
        guard let orgId = await self.loaders.currentOrgId() else {
            Self.logger.error("participants – no current session")
            self.failureKey = "feat.courses.detail.error.no_session"
            return
        }
        self.orgId = orgId
        self.courseTitle = await self.loaders.courseTitle(self.courseId, orgId) ?? self.courseId

        let lecturer: Bool
        do {
            let memberships = try await self.loaders.memberships(self.orgId)
            lecturer = Self.isLecturer(ofCourse: self.courseId, memberships: memberships)
        } catch {
            guard Task.isCancelled == false else { return }
            Self.logger.error(
                "participants – role lookup failed: \(String(describing: error), privacy: .private(mask: .hash))"
            )
            self.failureKey = "feat.courses.participants.error.message"
            return
        }
        self.failureKey = nil
        self.isLecturer = lecturer
        self.roleResolved = true
        Self.logger.info(
            "participants – isLecturer=\(lecturer, privacy: .public) courseId=\(self.courseId, privacy: .private(mask: .hash))"
        )
        guard lecturer else { return }
        await self.loadMembers()
    }

    private func loadMembers() async {
        self.sectionState = .loading
        do {
            let members = try await self.loaders.members(self.courseId, self.orgId)
            self.sectionState = members.isEmpty ? .empty : .loaded(members)
            Self.logger.info("participants – loaded \(members.count, privacy: .public) members")
        } catch is CancellationError {
            // View went away; leave state as-is.
        } catch {
            Self.logger
                .error(
                    "participants – member load failed: \(String(describing: error), privacy: .private(mask: .hash))"
                )
            self.sectionState = .error
        }
    }

    /// `true` when one membership belongs to `courseId` with a teaching role.
    static func isLecturer(ofCourse courseId: String, memberships: [Membership]) -> Bool {
        memberships.contains { membership in
            OwnCourseMembershipIndex.courseId(fromMembershipId: membership.id) == courseId
                && (membership.permission == "dozent" || membership.permission == "tutor")
        }
    }

    // MARK: - Messaging

    func messageMember(_ member: CourseMember) {
        self.contactComposer = self.composers.contact(UserSummary(member: member, orgId: self.orgId))
    }

    func messageAll() {
        self.massMailComposer = self.composers.massMail(self.courseId, self.courseTitle, self.orgId)
    }
}

extension ParticipantsSectionViewModel {
    /// Production wiring against the app's repositories and JSON:API client.
    convenience init(courseId: String, dependencies: AppDependencies) {
        let sessions = dependencies.sessionStateRepository
        let courses = dependencies.courseRepository
        let factory = dependencies.jsonApiClientFactory
        let lecturerRepository = dependencies.lecturerCommunicationRepository
        let userSearch = dependencies.userSearchRepository
        self.init(
            courseId: courseId,
            loaders: Loaders(
                currentOrgId: { await (try? sessions.loadCurrentSession())?.orgId },
                courseTitle: { courseId, orgId in
                    await (try? courses.find(id: courseId, orgId: orgId))?.displayTitle
                },
                memberships: { orgId in
                    let client = try await factory.make(forOrgId: orgId)
                    let resources = try await client.ownCourseMemberships()
                    return resources.map { Membership(id: $0.id, permission: $0.permission) }
                },
                members: { courseId, orgId in
                    try await lecturerRepository.courseMembers(courseId: courseId, orgId: orgId)
                }
            ),
            composers: ComposerFactory(
                contact: { recipient in
                    MessageComposerViewModel(
                        factory: factory,
                        sessionRepository: sessions,
                        userSearchRepository: userSearch,
                        presetRecipient: recipient
                    )
                },
                massMail: { courseId, courseTitle, orgId in
                    LecturerComposerViewModel(
                        mode: .massMail,
                        courseId: courseId,
                        courseTitle: courseTitle,
                        orgId: orgId,
                        repository: lecturerRepository
                    )
                }
            )
        )
    }
}
