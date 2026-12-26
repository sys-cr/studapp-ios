// UITestSeed.swift
// App
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Deterministic session for the accessibility UI tests of the signed-in
// area. The audit mode alone always starts logged out, so everything
// behind the login would be unreachable; this seed writes a session,
// an access token and a handful of records into the in-memory store so
// the tab shell, the chat list and a chat channel render without a
// single network call. DEBUG only – release builds never see it.

#if DEBUG

    import Foundation
    import OSLog
    import StudIpCore
    import StudIpPlatform
    import StudIpUI

    /// Token store of the seeded UI-test session: answers with the same
    /// dummy token for every institution, so the bootstrap finds a
    /// session instead of routing back to the login.
    actor SeededTokenStorage: TokenStorage {
        private var tokens: [String: OAuth2Tokens] = [:]

        func saveTokens(_ tokens: OAuth2Tokens, for orgId: String) async throws {
            self.tokens[orgId] = tokens
        }

        func loadTokens(for orgId: String) async throws -> OAuth2Tokens? {
            if let stored = self.tokens[orgId] { return stored }
            return OAuth2Tokens(
                accessToken: "ui-test",
                refreshToken: "ui-test",
                expiresAt: Date().addingTimeInterval(3_600),
                scope: []
            )
        }

        func deleteTokens(for orgId: String) async throws {
            self.tokens[orgId] = nil
        }
    }

    enum UITestSeed {
        private static let userId = "ui-test-user"
        private static let otherId = "ui-test-other"

        /// Writes session and content. Runs before the
        /// bootstrap reads the session, so the app comes up signed in.
        @MainActor
        static func apply(to dependencies: AppDependencies) async {
            let logger = Logger(subsystem: "de.studapp2.open", category: "uitest.seed")
            let organization = self.organization
            let orgId = organization.id
            logger.info("UI-test seed: seeding \(orgId, privacy: .private(mask: .hash))")
            HomeLayoutRepository.shared.activate(orgId: orgId)
            // Volatile on purpose: the run needs the chat card, but it is
            // the same app container the person uses on this simulator.
            HomeLayoutRepository.shared.registerVolatileVisibleSlots(
                HomeLayoutRepository.shared.visibleSlots().union([.blubber])
            )
            PinnedCoursesRepository.shared.activate(orgId: orgId)
            PinnedCoursesRepository.shared.registerVolatilePins(self.courses(orgId: orgId).map(\.id))
            try? await self.seedContent(dependencies, orgId: orgId)
            try? await self.seedSession(dependencies, organization: organization)
        }

        /// A fictional instance on the reserved example domain that offers
        /// chat, so the chat surfaces are reachable. Nothing is fetched.
        private static let organization: Organization = {
            func url(_ path: String) -> URL {
                guard let url = URL(string: "https://studip.example.org" + path) else {
                    preconditionFailure("UI-test seed URL is broken: \(path)")
                }
                return url
            }
            return Organization(
                id: "studip.example.org",
                title: "Universität Musterstadt",
                shortTitle: "UMS",
                jsonApiBaseUrl: url("/jsonapi.php/v1/"),
                oauth2AuthorizeUrl: url("/dispatch.php/api/oauth2/authorize"),
                oauth2TokenUrl: url("/jsonapi.php/v1/app-connect/token"),
                oauth2ClientId: "7",
                oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
                oauth2Scopes: ["api"],
                studipVersion: "6.3",
                features: ["courses", "files", "messages", BlubberCapability.featureKey],
                webHomeUrl: url("/"),
                studIpWebUrl: url("/")
            )
        }()

        private static func seedSession(
            _ dependencies: AppDependencies,
            organization: Organization
        ) async throws {
            let now = Date()
            try await dependencies.sessionStateRepository.save(
                SessionState(
                    orgId: organization.id,
                    loggedInAt: now,
                    lastForegroundAt: now,
                    orgSnapshot: JSONEncoder().encode(organization)
                )
            )
        }

        private static func seedContent(_ dependencies: AppDependencies, orgId: String) async throws {
            try await dependencies.userProfileRepository.upsert(
                UserProfile(
                    id: self.userId,
                    orgId: orgId,
                    username: "testuser",
                    formattedName: "Testnutzerin Ohne Daten",
                    givenName: "Testnutzerin",
                    familyName: "Ohne Daten",
                    role: .autor
                )
            )
            let courses = self.courses(orgId: orgId)
            for course in courses {
                try await dependencies.courseRepository.upsert(course)
            }
            try await dependencies.eventRepository.upsertAll(self.events(orgId: orgId, courses: courses))
            try await dependencies.blubberThreadRepository.upsertAll(self.threads(orgId: orgId, course: courses[0]))
            try await dependencies.blubberCommentRepository.upsertAll(self.comments(orgId: orgId))
            try await dependencies.scheduleSlotRepository.replaceAll(
                forOrgId: orgId,
                with: self.scheduleSlots(orgId: orgId, courses: courses)
            )
        }

        /// The first session's room with coordinates and a room-finder link,
        /// as the place route of an institution with the plugin delivers it.
        static let eventPlaces = EventPlaceLookup { event in
            guard event.id == "ui-test-event-1" else { return [] }
            return [EventPlace(
                name: "Geb. 1101 · A310",
                latitude: 52.3822,
                longitude: 9.7178,
                link: URL(string: "https://example.org/raumfinder?r=a310")
            )]
        }

        /// Two courses in different colour groups, both pinned for the run.
        private static func courses(orgId: String) -> [Course] {
            [
                Course(
                    id: "ui-test-course",
                    orgId: orgId,
                    title: "Mediävistik II",
                    number: "1234",
                    descriptionPlain: "Quellen und Methoden der mittelalterlichen Literatur.",
                    courseType: 1,
                    colorGroup: 3
                ),
                Course(id: "ui-test-course-2", orgId: orgId, title: "Datenbanksysteme", number: "5678", colorGroup: 6)
            ]
        }

        /// One weekly slot per course, so the timetable has something to show
        /// and its colour menu can be reached.
        private static func scheduleSlots(orgId: String, courses: [Course]) -> [ScheduleSlot] {
            [
                ScheduleSlot(
                    id: "ui-test-slot-1",
                    orgId: orgId,
                    origin: .course(courseId: courses[0].id),
                    title: courses[0].title,
                    description: nil,
                    weekday: 1,
                    start: TimeOfDay(hour: 10, minute: 0)!,
                    end: TimeOfDay(hour: 11, minute: 30)!
                ),
                ScheduleSlot(
                    id: "ui-test-slot-2",
                    orgId: orgId,
                    origin: .course(courseId: courses[1].id),
                    title: courses[1].title,
                    description: nil,
                    weekday: 3,
                    start: TimeOfDay(hour: 14, minute: 0)!,
                    end: TimeOfDay(hour: 15, minute: 30)!
                )
            ]
        }

        /// The next session starts in half an hour, a second one later today,
        /// and tomorrow's session of the first course is cancelled.
        private static func events(orgId: String, courses: [Course]) -> [Event] {
            let now = Date()
            let hour: TimeInterval = 3_600
            return [
                Event(
                    id: "ui-test-event-1",
                    orgId: orgId,
                    courseId: courses[0].id,
                    title: courses[0].title,
                    location: "Geb. 1101 · A310",
                    start: now.addingTimeInterval(hour / 2),
                    end: now.addingTimeInterval(2 * hour),
                    mkdate: now,
                    chdate: now
                ),
                Event(
                    id: "ui-test-event-2",
                    orgId: orgId,
                    courseId: courses[1].id,
                    title: courses[1].title,
                    location: "Geb. 3403 · Raum 012",
                    start: now.addingTimeInterval(3 * hour),
                    end: now.addingTimeInterval(4.5 * hour),
                    mkdate: now,
                    chdate: now
                ),
                Event(
                    id: "ui-test-event-3",
                    orgId: orgId,
                    courseId: courses[0].id,
                    title: courses[0].title,
                    location: "Geb. 1101 · A310",
                    start: now.addingTimeInterval(26 * hour),
                    end: now.addingTimeInterval(27.5 * hour),
                    mkdate: now,
                    chdate: now,
                    isCancelled: true
                )
            ]
        }

        private static func threads(orgId: String, course: Course) -> [BlubberThread] {
            let now = Date()
            return [
                self.thread(
                    id: BlubberThread.globalStreamId,
                    orgId: orgId,
                    contextType: .public,
                    contextId: nil,
                    name: "Globaler Blubber",
                    latestActivity: now.addingTimeInterval(-3_600)
                ),
                self.thread(
                    id: "ui-test-private",
                    orgId: orgId,
                    contextType: .private,
                    contextId: nil,
                    name: "Lerngruppe Algorithmen",
                    latestActivity: now.addingTimeInterval(-600)
                ),
                self.thread(
                    id: "ui-test-course-thread",
                    orgId: orgId,
                    contextType: .course,
                    contextId: course.id,
                    name: course.title,
                    latestActivity: now.addingTimeInterval(-7_200)
                )
            ]
        }

        private static func thread(
            id: String,
            orgId: String,
            contextType: BlubberContextType,
            contextId: String?,
            name: String,
            latestActivity: Date
        ) -> BlubberThread {
            BlubberThread(
                id: id,
                orgId: orgId,
                contextType: contextType,
                contextId: contextId,
                name: name,
                bodyHtml: nil,
                isCommentable: true,
                isWritable: false,
                isFollowed: true,
                latestActivity: latestActivity,
                mkdate: latestActivity.addingTimeInterval(-86_400),
                chdate: latestActivity,
                serverUnseenCount: nil,
                localVisitedAt: nil
            )
        }

        private static func comments(orgId: String) -> [BlubberComment] {
            let now = Date()
            return [
                self.comment(
                    id: "ui-test-comment-1",
                    orgId: orgId,
                    authorId: self.otherId,
                    authorName: "Kira Striebitz",
                    text: "Treffen wir uns vor der Vorlesung kurz vorm Hörsaal?",
                    at: now.addingTimeInterval(-900)
                ),
                self.comment(
                    id: "ui-test-comment-2",
                    orgId: orgId,
                    authorId: self.userId,
                    authorName: "Testnutzerin Ohne Daten",
                    text: "Ja, halb zehn am Eingang.",
                    at: now.addingTimeInterval(-600)
                )
            ]
        }

        private static func comment(
            id: String,
            orgId: String,
            authorId: String,
            authorName: String,
            text: String,
            at date: Date
        ) -> BlubberComment {
            BlubberComment(
                id: id,
                orgId: orgId,
                threadId: "ui-test-private",
                authorId: authorId,
                authorName: authorName,
                bodyHtml: text,
                bodyPlain: text,
                contentRaw: text,
                isWritable: authorId == self.userId,
                mkdate: date,
                chdate: date
            )
        }
    }

#endif
