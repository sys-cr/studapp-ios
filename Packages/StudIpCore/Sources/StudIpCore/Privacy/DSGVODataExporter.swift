//
// DSGVODataExporter.swift
// StudIpCore / Privacy
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// GDPR access / data-portability function (Art. 15 + 20). Two output
// formats are offered side by side:
//
// - **PDF** (Art. 15 – right of access, human-readable summary) –
//   rendered in the app's corporate design by
//   `App/Features/Settings/DSGVOPDFRenderer.swift`.
// - **JSON** (Art. 20 – right to portability, machine-readable
//   structured format) – produced here via `encodeJSON(bundle:)`.
//
// The same `ExportBundle` feeds both rendering paths; offering both
// keeps Art. 15 + Art. 20 covered in their respective natural
// formats and lets the user pick what matches their workflow.
//
// Strict GDPR scope: the bundle contains only *personal data* (Art. 4(1))
// or data the user provided themselves (Art. 20). Institutional content
// merely cached (semester definitions, course dates, announcements,
// file catalog) is excluded – the user can find those on Stud.IP web.
// The PDF explains this scoping on its cover page under
// "What is *not* in this export and why".
//
// Bundle content (`ExportBundle`):
// - version (5)
// - exportedAt (ISO-8601)
// - orgId (organization slug)
// - userProfile (UserProfile?) ← PII
// - courseMemberships ([CourseMembership]) ← membership facts
// - timetableEntries ([ScheduleSlot]) ← entries the person made themselves
// - personalEvents ([Event]) ← calendar entries without a course
// - messages ([Message]) ← personal correspondence
// - openedFiles ([OpenedFileRef]) ← usage trace (lastOpenedAt)
// - blubberChannels ([ExportedBlubberChannel]) ← chat channels + local read marker
// - blubberComments ([BlubberComment]) ← locally kept chat windows
// - unsentMessages ([ExportedUnsentMessage]) ← own chat messages that
//   have not reached Stud.IP
// - unfinishedChat (ExportedUnfinishedChat?) ← a new chat that was not
//   finished: its people and first message
// - forumDiscussions ([ForumDiscussion]) ← forum discussions opened or
//   listed, with the unread count and whether the person wrote in them or
//   subscribed to them
// - forumPostings ([ForumPosting]) ← locally kept postings with authors
//   and reactions
// - pendingEnrolments ([PendingEnrolment]) ← courses awaited, with the
//   day the person signed up and the day the app last looked
// - hiddenAuthors ([ExportedHiddenAuthor]) ← people the person hid
// - appSettings (ExportedAppSettings) ← set by the user
//
// **Intentionally not included** (see the PDF cover page for the full
// legal reasoning):
// - **Tokens / auth material** (Keychain) – authentication material,
//   not personal data (Art. 4(1)). The key of a calendar subscription
//   is kept the same way and left out for the same reason.
// - **SyncOperations** – sync state markers, reproducible from the server.
// - **Semester / course dates / announcements / file catalog** –
//   institutional content, not user-specific; accessible at any time
//   via Stud.IP web.
//

import Foundation

/// Service that assembles a GDPR-compliant `ExportBundle` per `orgId`.
/// Platform-neutral; the UI layer then renders the bundle into PDF in
/// the app's corporate design.
public actor DSGVODataExporter {
    /// Version of the export bundle format written by this exporter.
    public static let formatVersion = 5

    /// Max number of opened files the repo returns. 100 000 covers two orders of magnitude beyond a typical university
    /// cache.
    private static let fileRefScanLimit = 100_000

    private let userProfileRepository: any UserProfileRepository
    private let courseRepository: any CourseRepository
    private let scheduleSlotRepository: any ScheduleSlotRepository
    private let eventRepository: any EventRepository
    private let messageRepository: any MessageRepository
    private let fileRefRepository: any FileRefRepository
    private let blubberThreadRepository: any BlubberThreadRepository
    private let blubberCommentRepository: any BlubberCommentRepository
    private let blubberOutboxRepository: any BlubberOutboxRepository
    private let blubberDraftStore: any BlubberDraftStore
    private let forumDiscussionRepository: any ForumDiscussionRepository
    private let forumPostingRepository: any ForumPostingRepository

    /// Creates an exporter that reads from the given local repositories.
    public init(
        userProfileRepository: any UserProfileRepository,
        courseRepository: any CourseRepository,
        scheduleSlotRepository: any ScheduleSlotRepository,
        eventRepository: any EventRepository,
        messageRepository: any MessageRepository,
        fileRefRepository: any FileRefRepository,
        blubberThreadRepository: any BlubberThreadRepository,
        blubberCommentRepository: any BlubberCommentRepository,
        blubberOutboxRepository: any BlubberOutboxRepository,
        blubberDraftStore: any BlubberDraftStore,
        forumDiscussionRepository: any ForumDiscussionRepository,
        forumPostingRepository: any ForumPostingRepository
    ) {
        self.userProfileRepository = userProfileRepository
        self.courseRepository = courseRepository
        self.scheduleSlotRepository = scheduleSlotRepository
        self.eventRepository = eventRepository
        self.messageRepository = messageRepository
        self.fileRefRepository = fileRefRepository
        self.blubberThreadRepository = blubberThreadRepository
        self.blubberCommentRepository = blubberCommentRepository
        self.blubberOutboxRepository = blubberOutboxRepository
        self.blubberDraftStore = blubberDraftStore
        self.forumDiscussionRepository = forumDiscussionRepository
        self.forumPostingRepository = forumPostingRepository
    }

    /// Assembles the GDPR bundle.
    ///
    /// - Parameters:
    ///   - orgId: Organization slug. Only the cache of **this** org is
    ///     exported (tenant isolation).
    ///   - appSettings: Snapshot of the app-internal user preferences
    ///     (`UserDefaults`). Captured by the caller (UI layer) and passed
    ///     in, so the exporter stays pure (no `UserDefaults` coupling in
    ///     the domain layer).
    ///   - pendingEnrolments: Courses this device is waiting for a place
    ///     in. Kept in `UserDefaults` by the app layer and passed in for
    ///     the same reason as `appSettings`.
    ///   - hiddenAuthors: People the person hid. Kept in `UserDefaults` by
    ///     the app layer as well.
    ///   - now: Optional timestamp source for tests.
    public func exportBundle(
        forOrgId orgId: String,
        appSettings: ExportedAppSettings,
        pendingEnrolments: [PendingEnrolment] = [],
        hiddenAuthors: [ExportedHiddenAuthor] = [],
        now: Date = Date()
    ) async throws -> ExportBundle {
        // Read-only, collision-free reads in parallel via `async let`.
        async let profile = try await userProfileRepository.find(forOrgId: orgId)
        async let courses = try await courseRepository.all(forOrgId: orgId)
        async let messages = try await messageRepository.all(forOrgId: orgId)
        async let fileRefs = try await fileRefRepository.recentlyOpened(
            orgId: orgId,
            limit: Self.fileRefScanLimit
        )

        let memberships = try await courses.map {
            CourseMembership(id: $0.id, title: $0.title)
        }
        // Blubber: every locally kept channel and comment window. Art. 15
        // covers what is stored, and the stored window is bounded by the
        // retention rule; the read marker is the only client-side datum.
        let channels = try await blubberThreadRepository.all(forOrgId: orgId)
        var chatComments: [BlubberComment] = []
        for channel in channels {
            chatComments += try await self.blubberCommentRepository.all(threadId: channel.id, orgId: orgId)
        }
        let chats = channels.map {
            ExportedBlubberChannel(
                id: $0.id,
                name: $0.name,
                contextType: $0.contextType,
                contextId: $0.contextId,
                localVisitedAt: $0.localVisitedAt
            )
        }

        // Only files with a real usage trace – the existence of a cached
        // file itself is not personal data, but *having opened it*
        // (`lastOpenedAt`) is.
        let opened = try await fileRefs.compactMap { f -> OpenedFileRef? in
            guard let lastOpenedAt = f.lastOpenedAt else { return nil }
            return OpenedFileRef(
                id: f.id,
                name: f.name,
                mimeType: f.mimeType,
                filesize: f.filesize,
                lastOpenedAt: lastOpenedAt
            )
        }

        return try await ExportBundle(
            version: Self.formatVersion,
            exportedAt: now,
            orgId: orgId,
            userProfile: profile,
            courseMemberships: memberships,
            timetableEntries: self.scheduleSlotRepository.all(forOrgId: orgId).filter { $0.origin == .personal },
            personalEvents: self.eventRepository.all(forOrgId: orgId).filter { $0.courseId == nil },
            messages: messages,
            openedFiles: opened,
            blubberChannels: chats,
            blubberComments: chatComments,
            unsentMessages: self.blubberOutboxRepository.all(forOrgId: orgId).map(ExportedUnsentMessage.init),
            unfinishedChat: self.blubberDraftStore.load(forOrgId: orgId).map(ExportedUnfinishedChat.init),
            forumDiscussions: self.forumDiscussionRepository.all(forOrgId: orgId),
            forumPostings: self.forumPostingRepository.all(forOrgId: orgId),
            pendingEnrolments: pendingEnrolments,
            hiddenAuthors: hiddenAuthors,
            appSettings: appSettings
        )
    }

    /// Suggests a filename for the export –
    /// `studapp-export-<orgId>-<YYYY-MM-DD>.<ext>`. The caller uses it
    /// when writing the temp file URL and as the share-sheet title.
    ///
    /// - Parameters:
    ///   - orgId: Organization the export belongs to; part of the name.
    ///   - date: Day the export was made; part of the name.
    ///   - format: Output format – drives the extension.
    public nonisolated static func suggestedFilename(
        forOrgId orgId: String,
        date: Date = Date(),
        format: ExportFormat = .pdf
    ) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let dateString = formatter.string(from: date)
        // Sanitize orgId for filenames (defensive – orgId is an internal
        // ASCII slug, but we don't rely on that here).
        let safe = orgId
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined(separator: "-")
        return "studapp-export-\(safe)-\(dateString).\(format.fileExtension)"
    }

    /// Serializes the export bundle to JSON (UTF-8, pretty-printed with
    /// sorted keys + ISO-8601 dates). The result is suitable both as a
    /// machine-readable Art. 20 portability format **and** as a
    /// human-glanceable plaintext fallback. `nonisolated static` so
    /// callers don't have to hop onto the actor for a pure transform.
    public nonisolated static func encodeJSON(bundle: ExportBundle) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(bundle)
    }
}

/// Output format options for the GDPR export. Drives both the
/// rendering pipeline (PDF vs. JSON encoding) and the suggested
/// filename extension.
public enum ExportFormat: String, Sendable, CaseIterable {
    /// PDF (human-readable summary, Art. 15 right of access).
    /// styled in the app's corporate design via `DSGVOPDFRenderer`.
    case pdf

    /// JSON (machine-readable structured format, Art. 20 portability).
    /// Pretty-printed, ISO-8601 dates, sorted keys – diff-friendly.
    case json

    /// Filename extension (without leading dot).
    public var fileExtension: String {
        self.rawValue
    }
}

/// In-memory representation of the GDPR export. Rendered to PDF by the
/// `DSGVOPDFRenderer` (app layer). `Codable` is preserved so the bundle
/// can be serialized or compared against snapshots in tests.
public struct ExportBundle: Codable, Sendable {
    /// Format version of this bundle.
    public let version: Int
    /// Time the export was created.
    public let exportedAt: Date
    /// Organization the exported data belongs to.
    public let orgId: String
    /// Locally stored user profile, if any.
    public let userProfile: UserProfile?
    /// Courses the user is a member of.
    public let courseMemberships: [CourseMembership]
    /// Timetable entries the person made (format version 5).
    public let timetableEntries: [ScheduleSlot]
    /// Calendar entries without a course (format version 5).
    public let personalEvents: [Event]
    /// Locally stored messages.
    public let messages: [Message]
    /// Files the user has opened in the app.
    public let openedFiles: [OpenedFileRef]
    /// Locally kept Blubber channels (format version 2).
    public let blubberChannels: [ExportedBlubberChannel]
    /// Locally kept Blubber comment windows (format version 2).
    public let blubberComments: [BlubberComment]
    /// Own chat messages that have not reached Stud.IP (format version 5).
    public let unsentMessages: [ExportedUnsentMessage]
    /// A new chat that was not finished, if any (format version 5).
    public let unfinishedChat: ExportedUnfinishedChat?
    /// Locally kept forum discussions (format version 4).
    public let forumDiscussions: [ForumDiscussion]
    /// Locally kept forum postings with their reactions (format version 4).
    public let forumPostings: [ForumPosting]
    /// Courses this device is waiting for a place in (format version 3).
    public let pendingEnrolments: [PendingEnrolment]
    /// People the person hid in the app (format version 5).
    public let hiddenAuthors: [ExportedHiddenAuthor]
    public let appSettings: ExportedAppSettings

    /// Creates a bundle from already collected export data.
    public init(
        version: Int,
        exportedAt: Date,
        orgId: String,
        userProfile: UserProfile?,
        courseMemberships: [CourseMembership],
        timetableEntries: [ScheduleSlot] = [],
        personalEvents: [Event] = [],
        messages: [Message],
        openedFiles: [OpenedFileRef],
        blubberChannels: [ExportedBlubberChannel] = [],
        blubberComments: [BlubberComment] = [],
        unsentMessages: [ExportedUnsentMessage] = [],
        unfinishedChat: ExportedUnfinishedChat? = nil,
        forumDiscussions: [ForumDiscussion] = [],
        forumPostings: [ForumPosting] = [],
        pendingEnrolments: [PendingEnrolment] = [],
        hiddenAuthors: [ExportedHiddenAuthor] = [],
        appSettings: ExportedAppSettings
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.orgId = orgId
        self.userProfile = userProfile
        self.courseMemberships = courseMemberships
        self.timetableEntries = timetableEntries
        self.personalEvents = personalEvents
        self.messages = messages
        self.openedFiles = openedFiles
        self.blubberChannels = blubberChannels
        self.blubberComments = blubberComments
        self.unsentMessages = unsentMessages
        self.unfinishedChat = unfinishedChat
        self.forumDiscussions = forumDiscussions
        self.forumPostings = forumPostings
        self.pendingEnrolments = pendingEnrolments
        self.hiddenAuthors = hiddenAuthors
        self.appSettings = appSettings
    }
}

/// An own chat message that waits on the device.
public struct ExportedUnsentMessage: Codable, Sendable, Hashable, Identifiable {
    /// Local ID of the message.
    public let id: String
    /// Channel it was written in.
    public let threadId: String
    /// The text.
    public let content: String
    /// When it was written.
    public let createdAt: Date

    /// Takes over what the person wrote, not the state of the delivery.
    public init(_ item: BlubberOutboxItem) {
        self.id = item.id
        self.threadId = item.threadId
        self.content = item.content
        self.createdAt = item.createdAt
    }
}

/// A new private chat that was not finished.
public struct ExportedUnfinishedChat: Codable, Sendable, Hashable {
    /// Names of the people it is for.
    public let participants: [String]
    /// The first message.
    public let message: String

    /// Takes over what the person entered, not how far the attempt got.
    public init(_ draft: BlubberPrivateChatDraft) {
        self.participants = draft.participants.map(\.formattedName)
        self.message = draft.message
    }
}

/// A person whose posts and messages the person hid in the app.
public struct ExportedHiddenAuthor: Codable, Sendable, Hashable, Identifiable {
    /// Stud.IP user ID.
    public let id: String
    /// Display name at the time of hiding, where the app knew one.
    public let name: String?
    /// When the person was hidden.
    public let hiddenAt: Date

    /// Creates an export row.
    public init(id: String, name: String?, hiddenAt: Date) {
        self.id = id
        self.name = name
        self.hiddenAt = hiddenAt
    }
}

/// Enrollment fact: only the course ID + title, *not* description,
/// location, schedule, or instructors – that institutional content is
/// not personal data and is not part of the GDPR export.
public struct CourseMembership: Codable, Sendable, Hashable, Identifiable {
    /// Course ID.
    public let id: String
    /// Course title.
    public let title: String

    /// Creates a membership entry.
    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// "Opened" trace of a file. Extracted from the local `FileRef`,
/// filtered to entries with `lastOpenedAt != nil`. The fact
/// "you opened this file" *is* personal data (behavioral / usage data);
/// the file *content* is not, and is not present here at all
/// (it lives in the system file cache).
public struct OpenedFileRef: Codable, Sendable, Hashable, Identifiable {
    /// File reference ID.
    public let id: String
    /// File name.
    public let name: String
    /// MIME type of the file.
    public let mimeType: String
    /// File size in bytes.
    public let filesize: Int64
    /// Last time the user opened the file in the app.
    public let lastOpenedAt: Date

    /// Creates an opened-file entry.
    public init(
        id: String,
        name: String,
        mimeType: String,
        filesize: Int64,
        lastOpenedAt: Date
    ) {
        self.id = id
        self.name = name
        self.mimeType = mimeType
        self.filesize = filesize
        self.lastOpenedAt = lastOpenedAt
    }
}

/// Snapshot of the user-set app preferences. The caller (UI layer)
/// reads the values from `UserDefaults` / `@AppStorage` and passes them
/// in – the exporter itself knows no platform APIs.
///
/// Every switch the person has set belongs here: Art. 15 covers the
/// choices made in the app, not only the content fetched from Stud.IP.
/// What stays out is display state the app derives per course (colours,
/// card arrangement, the canteen favourite); the export's cover page
/// names it.
public struct ExportedAppSettings: Codable, Sendable, Hashable {
    /// `analytics.matomo.enabled` – default `false`.
    public let matomoOptIn: Bool

    /// Light/dark override, as stored: `system`, `light` or `dark`.
    public let appearance: String

    /// Chosen colour scheme, `nil` while the institution's own is used.
    public let colorSchemeId: String?

    /// Low-barrier mode.
    public let lowBarrierMode: Bool

    /// Whether the app hands its content to the iPhone's search.
    public let deviceSearchEnabled: Bool

    /// Whether the app language follows the Stud.IP profile.
    public let followStudIpLanguage: Bool

    /// Notifications switch.
    public let notificationsEnabled: Bool

    /// Background refresh switch.
    public let backgroundSyncEnabled: Bool

    /// Reminders before sessions, and how far ahead they fire.
    public let sessionRemindersEnabled: Bool
    public let sessionReminderLeadMinutes: Int

    /// Courses pinned to the home screen's quick access.
    public let pinnedCourseIds: [String]

    /// Creates the settings snapshot. Everything but the analytics
    /// opt-in has a default, so a test that only cares about one switch
    /// stays readable.
    public init(
        matomoOptIn: Bool,
        appearance: String = "system",
        colorSchemeId: String? = nil,
        lowBarrierMode: Bool = false,
        deviceSearchEnabled: Bool = true,
        followStudIpLanguage: Bool = false,
        notificationsEnabled: Bool = false,
        backgroundSyncEnabled: Bool = true,
        sessionRemindersEnabled: Bool = false,
        sessionReminderLeadMinutes: Int = 0,
        pinnedCourseIds: [String] = []
    ) {
        self.matomoOptIn = matomoOptIn
        self.appearance = appearance
        self.colorSchemeId = colorSchemeId
        self.lowBarrierMode = lowBarrierMode
        self.deviceSearchEnabled = deviceSearchEnabled
        self.followStudIpLanguage = followStudIpLanguage
        self.notificationsEnabled = notificationsEnabled
        self.backgroundSyncEnabled = backgroundSyncEnabled
        self.sessionRemindersEnabled = sessionRemindersEnabled
        self.sessionReminderLeadMinutes = sessionReminderLeadMinutes
        self.pinnedCourseIds = pinnedCourseIds
    }
}

/// A Blubber channel as it appears in the data export.
public struct ExportedBlubberChannel: Codable, Sendable, Hashable, Identifiable {
    /// Thread ID.
    public let id: String
    /// Display name.
    public let name: String
    /// Kind of channel.
    public let contextType: BlubberContextType
    /// Course or institute the channel belongs to.
    public let contextId: String?
    /// The client-local read marker.
    public let localVisitedAt: Date?

    /// Creates an export row.
    public init(id: String, name: String, contextType: BlubberContextType, contextId: String?, localVisitedAt: Date?) {
        self.id = id
        self.name = name
        self.contextType = contextType
        self.contextId = contextId
        self.localVisitedAt = localVisitedAt
    }
}
