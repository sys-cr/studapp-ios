//
//  DSGVOPDFPageBuilder.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Page-pagination logic for ``DSGVOPDFRenderer``.
//
//  - `buildPages(from:)` is the entry point: composes the flat block
//    stream (section headers + cards) and packs them onto pages.
//  - `paginate(blocks:)` does the greedy pack respecting the inline
//    spacing model.
//  - Card mappers translate domain objects (UserProfile, Message,
//    OpenedFileRef, …) into renderer-side `DSGVOPDFCard` values.
//  - Date formatters and `String` extensions used by the mappers.
//
//  All functions are intentionally file-scope (no namespace type) – the
//  renderer is single-instance, and a wrapper struct would not buy any
//  encapsulation.
//

import StudIpCore
import StudIpUI
import SwiftUI

// Long literal block-labels (DSGVO Art. 13/17/20 wording) read better
// unbroken – the file is layout glue around translated user-facing
// prose, not logic.
// swiftlint:disable line_length

// MARK: - Page Builder

/// Distributes the bundle across logical pages. Cover first, then a
/// single contiguous block stream across all sections that is greedy
/// distributed to pages.
///
/// Body is a flat sequence of cover-block + per-section
/// stream-construction calls – long but uncomplicated. Splitting into
/// sub-functions would shuffle local variables across helper bodies
/// without reducing real complexity.
@MainActor
// swiftlint:disable:next function_body_length
func buildPages(from bundle: ExportBundle) async -> [DSGVOPDFPage] {
    var pages: [DSGVOPDFPage] = []

    let totals: [DSGVOPDFSectionTotal] = [
        .init(label: String(localized: "feat.settings.gdpr.section.profile"), count: bundle.userProfile == nil ? 0 : 1),
        .init(label: String(localized: "feat.settings.gdpr.section.courses"), count: bundle.courseMemberships.count),
        .init(label: String(localized: "feat.settings.gdpr.section.own_dates"), count: ownDateCards(bundle).count),
        .init(label: String(localized: "feat.settings.gdpr.section.messages"), count: bundle.messages.count),
        .init(label: String(localized: "feat.settings.gdpr.section.files"), count: bundle.openedFiles.count),
        .init(label: String(localized: "feat.settings.gdpr.section.blubber"), count: blubberCards(bundle).count),
        .init(label: String(localized: "feat.settings.gdpr.section.forum"), count: bundle.forumDiscussions.count),
        .init(label: String(localized: "feat.settings.hidden_authors.title"), count: bundle.hiddenAuthors.count),
        .init(
            label: String(localized: "feat.settings.gdpr.section.enrolments"),
            count: bundle.pendingEnrolments.count
        ),
        .init(label: String(localized: "feat.settings.gdpr.section.settings"), count: 1)
    ]

    let exclusions: [DSGVOPDFExclusion] = [
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.tokens.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.tokens.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.course_content.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.course_content.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.announcements.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.announcements.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.semesters.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.semesters.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.file_catalogue.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.file_catalogue.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.file_contents.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.file_contents.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.audit_logs.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.audit_logs.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.calendar_key.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.calendar_key.reason")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.exclusion.display_state.label"),
            reason: String(localized: "feat.settings.gdpr.exclusion.display_state.reason")
        )
    ]

    pages.append(.cover(DSGVOPDFCover(
        exportedAt: bundle.exportedAt,
        orgId: bundle.orgId,
        formatVersion: bundle.version,
        totals: totals,
        exclusions: exclusions
    )))

    var blocks: [DSGVOPDFContentBlock] = []

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.profile"),
        subtitle: String(localized: "feat.settings.gdpr.section.profile.subtitle"),
        cards: bundle.userProfile.map { [profileCard($0)] } ?? [],
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.courses"),
        subtitle: String(localized: "feat.settings.gdpr.section.courses.subtitle"),
        cards: bundle.courseMemberships.map(membershipCard),
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.own_dates"),
        subtitle: String(localized: "feat.settings.gdpr.section.own_dates.subtitle"),
        cards: ownDateCards(bundle),
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.messages"),
        subtitle: String(localized: "feat.settings.gdpr.section.messages.subtitle"),
        cards: bundle.messages.map(messageCard),
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.files"),
        subtitle: String(localized: "feat.settings.gdpr.section.files.subtitle"),
        cards: bundle.openedFiles.map(openedFileCard),
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.blubber"),
        subtitle: String(localized: "feat.settings.gdpr.section.blubber.subtitle"),
        cards: blubberCards(bundle),
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.forum"),
        subtitle: String(localized: "feat.settings.gdpr.section.forum.subtitle"),
        cards: bundle.forumDiscussions.map {
            forumDiscussionCard($0, postings: bundle.forumPostings, userId: bundle.userProfile?.id)
        },
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.hidden_authors.title"),
        subtitle: String(localized: "feat.settings.gdpr.section.hidden_authors.subtitle"),
        cards: bundle.hiddenAuthors.map(hiddenAuthorCard),
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.enrolments"),
        subtitle: String(localized: "feat.settings.gdpr.section.enrolments.subtitle"),
        cards: bundle.pendingEnrolments.map(pendingEnrolmentCard),
        into: &blocks
    )

    appendSection(
        title: String(localized: "feat.settings.gdpr.section.settings"),
        subtitle: String(localized: "feat.settings.gdpr.section.settings.subtitle"),
        cards: [appSettingsCard(bundle.appSettings)],
        into: &blocks
    )

    await pages.append(contentsOf: paginate(blocks: blocks))
    return pages
}

func appendSection(
    title: String,
    subtitle: String,
    cards: [DSGVOPDFCard],
    into blocks: inout [DSGVOPDFContentBlock]
) {
    blocks.append(.sectionHeader(DSGVOPDFSectionHeader(title: title, subtitle: subtitle)))
    if cards.isEmpty {
        blocks.append(.emptyState)
    } else {
        for card in cards {
            blocks.append(.card(card))
        }
    }
}

/// Greedy pack of the block stream into content pages. Measures each
/// block at its real height and starts a new page as soon as the next
/// block would exceed the current page's budget. A card taller than a page
/// is continued on the next ones (see ``splitToFit(_:)``).
///
/// Measuring takes the main actor; it is given back after every block so
/// the app stays responsive with a large account.
@MainActor
func paginate(blocks: [DSGVOPDFContentBlock]) async -> [DSGVOPDFPage] {
    var packer = DSGVOPDFPagePacker()
    for block in blocks {
        let height = measureBlockHeight(block)
        if case let .card(card) = block, height > pdfContentBudget {
            for part in splitToFit(card) {
                packer.add(.card(part), height: measureBlockHeight(.card(part)))
            }
        } else {
            packer.add(block, height: height)
        }
        await Task.yield()
    }
    return packer.finished()
}

/// The page being filled and the ones before it.
struct DSGVOPDFPagePacker {
    private var pages: [DSGVOPDFPage] = []
    private var current: [DSGVOPDFContentBlock] = []
    private var used: CGFloat = 0

    /// Top spacing per block is context-dependent (see
    /// ``spacingBefore(_:after:)``): zero at the top of a page, larger
    /// before a new subheading, otherwise the normal block spacing.
    mutating func add(_ block: DSGVOPDFContentBlock, height: CGFloat) {
        let needed = height + spacingBefore(block, after: self.current.last)
        if self.used + needed > pdfContentBudget, self.current.isEmpty == false {
            self.pages.append(.content(self.current))
            self.current = [block]
            // First block on a new page -> no top spacing.
            self.used = height
        } else {
            self.current.append(block)
            self.used += needed
        }
    }

    func finished() -> [DSGVOPDFPage] {
        self.current.isEmpty ? self.pages : self.pages + [.content(self.current)]
    }
}

/// A card that is taller than a page as several that each fit one. Nothing
/// limits the length of an unsent message, and the export has to show it all.
@MainActor
func splitToFit(_ card: DSGVOPDFCard) -> [DSGVOPDFCard] {
    var parts: [DSGVOPDFCard] = []
    var rows: [DSGVOPDFRow] = []
    func part(_ rows: [DSGVOPDFRow]) -> DSGVOPDFCard {
        DSGVOPDFCard(id: parts.isEmpty ? card.id : "\(card.id)-\(parts.count + 1)", title: card.title, rows: rows)
    }
    for row in card.rows.flatMap(\.pieces) {
        if rows.isEmpty == false, measureBlockHeight(.card(part(rows + [row]))) > pdfContentBudget {
            parts.append(part(rows))
            rows = []
        }
        rows.append(row)
    }
    return parts + [part(rows)]
}

extension DSGVOPDFRow {
    /// The row as rows of a few lines each; only the first carries the label.
    var pieces: [DSGVOPDFRow] {
        var pieces: [DSGVOPDFRow] = []
        var rest = self.value[...]
        repeat {
            let piece = Self.firstPiece(of: rest)
            pieces.append(DSGVOPDFRow(label: pieces.isEmpty ? self.label : "", value: String(piece)))
            // The line break or space at the cut is what the new row stands for.
            rest = rest[piece.endIndex...]
            if rest.first?.isWhitespace == true { rest = rest.dropFirst() }
        } while rest.isEmpty == false
        return pieces
    }

    private static func firstPiece(of text: Substring) -> Substring {
        let start = text.prefix(600)
        let lines = start.split(separator: "\n", maxSplits: 8, omittingEmptySubsequences: false)
        if lines.count > 8 { return start[..<lines[7].endIndex] }
        guard start.endIndex < text.endIndex, text[start.endIndex].isWhitespace == false,
              let space = start.lastIndex(where: \.isWhitespace), space > start.startIndex
        else { return start }
        return start[..<space]
    }
}

/// Computes the top spacing for `block` relative to its predecessor.
/// `nil` for `previous` means: first block on the page – spacing is 0
/// (no wasted air at the page top).
///
/// Otherwise: ``pdfSectionGap`` before a
/// ``DSGVOPDFContentBlock/sectionHeader(_:)``, ``pdfBlockSpacing``
/// before everything else.
func spacingBefore(
    _ block: DSGVOPDFContentBlock,
    after previous: DSGVOPDFContentBlock?
) -> CGFloat {
    guard previous != nil else { return 0 }
    switch block {
    case .sectionHeader: return pdfSectionGap
    case .card, .emptyState: return pdfBlockSpacing
    }
}

/// Measures a block at its real render height via
/// `UIHostingController.sizeThatFits(in:)`.
@MainActor
func measureBlockHeight(_ block: DSGVOPDFContentBlock) -> CGFloat {
    let view = switch block {
    case let .sectionHeader(h):
        AnyView(DSGVOPDFSectionHeaderView(header: h))
    case let .card(c):
        AnyView(DSGVOPDFCardView(card: c))
    case .emptyState:
        AnyView(DSGVOPDFEmptyStateView())
    }
    let host = UIHostingController(
        rootView: view
            .frame(width: pdfContentWidth)
            .fixedSize(horizontal: false, vertical: true)
    )
    host.view.backgroundColor = .clear
    let target = CGSize(width: pdfContentWidth, height: .greatestFiniteMagnitude)
    return host.sizeThatFits(in: target).height
}

// MARK: - Card Mappers

func profileCard(_ p: UserProfile) -> DSGVOPDFCard {
    var rows: [DSGVOPDFRow] = [
        .init(label: String(localized: "feat.settings.gdpr.row.display_name"), value: p.formattedName),
        .init(label: String(localized: "feat.settings.gdpr.row.given_name"), value: p.givenName),
        .init(label: String(localized: "feat.settings.gdpr.row.family_name"), value: p.familyName),
        .init(label: String(localized: "feat.settings.gdpr.row.username"), value: p.username),
        .init(label: String(localized: "feat.settings.gdpr.row.role"), value: String(describing: p.role)),
        .init(label: String(localized: "feat.settings.gdpr.row.user_id"), value: p.id)
    ]
    if let email = p
        .email { rows.append(.init(label: String(localized: "feat.settings.gdpr.row.email"), value: email)) }
    return DSGVOPDFCard(id: p.id, title: p.formattedName, rows: rows)
}

func membershipCard(_ m: CourseMembership) -> DSGVOPDFCard {
    DSGVOPDFCard(id: m.id, title: m.title, rows: [
        .init(label: String(localized: "feat.settings.gdpr.row.course_id"), value: m.id)
    ])
}

func ownDateCards(_ bundle: ExportBundle) -> [DSGVOPDFCard] {
    bundle.timetableEntries.map(timetableEntryCard) + bundle.personalEvents.map(personalEventCard)
}

func timetableEntryCard(_ entry: ScheduleSlot) -> DSGVOPDFCard {
    let weekdays = Calendar.current.standaloneWeekdaySymbols
    let day = weekdays.indices.contains(entry.weekday) ? weekdays[entry.weekday] : String(entry.weekday)
    let details = entry.description ?? ""
    return DSGVOPDFCard(id: "slot-\(entry.id)", title: entry.title, rows: [
        .init(label: String(localized: "feat.settings.gdpr.row.weekday"), value: day),
        .init(label: String(localized: "feat.settings.gdpr.row.start"), value: entry.start.description),
        .init(label: String(localized: "feat.settings.gdpr.row.end"), value: entry.end.description)
    ] + (details.isEmpty ? [] : [.init(label: String(localized: "feat.settings.gdpr.row.content"), value: details)]))
}

func personalEventCard(_ event: Event) -> DSGVOPDFCard {
    let details = [event.location ?? "", event.descriptionPlain].filter { $0.isEmpty == false }
    return DSGVOPDFCard(id: "event-\(event.id)", title: event.title, rows: [
        .init(label: String(localized: "feat.settings.gdpr.row.start"), value: dateTimeString(event.start)),
        .init(label: String(localized: "feat.settings.gdpr.row.end"), value: dateTimeString(event.end))
    ] + details.map { .init(label: String(localized: "feat.settings.gdpr.row.content"), value: $0) })
}

func messageCard(_ m: Message) -> DSGVOPDFCard {
    // Message bodies are never stored on the device (privacy: data
    // minimisation), so only metadata is exported. The content is
    // intentionally not disclosed locally – it lives only in Stud.IP.
    let rows: [DSGVOPDFRow] = [
        .init(label: String(localized: "feat.settings.gdpr.row.created"), value: dateTimeString(m.mkdate)),
        .init(
            label: String(localized: "feat.settings.gdpr.row.read"),
            value: m
                .isRead ? String(localized: "feat.settings.gdpr.value.yes") :
                String(localized: "feat.settings.gdpr.value.no")
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.row.content"),
            value: String(localized: "feat.settings.gdpr.value.content_not_stored")
        )
    ]
    return DSGVOPDFCard(
        id: m.id,
        title: m.subject.isEmpty ? String(localized: "feat.settings.gdpr.value.no_subject") : m.subject,
        rows: rows
    )
}

func openedFileCard(_ f: OpenedFileRef) -> DSGVOPDFCard {
    DSGVOPDFCard(id: f.id, title: f.name, rows: [
        .init(label: String(localized: "feat.settings.gdpr.row.last_opened"), value: dateTimeString(f.lastOpenedAt)),
        .init(
            label: String(localized: "feat.settings.gdpr.row.size"),
            value: ByteCountFormatter.string(fromByteCount: f.filesize, countStyle: .file)
        ),
        .init(label: String(localized: "feat.settings.gdpr.row.type"), value: f.mimeType.isEmpty ? "–" : f.mimeType)
    ])
}

/// The channels, then what the person wrote that is only on this device.
func blubberCards(_ bundle: ExportBundle) -> [DSGVOPDFCard] {
    bundle.blubberChannels.map { blubberChannelCard($0, comments: bundle.blubberComments) }
        + bundle.unsentMessages.map(unsentMessageCard)
        + (bundle.unfinishedChat.map { [unfinishedChatCard($0)] } ?? [])
}

func unsentMessageCard(_ message: ExportedUnsentMessage) -> DSGVOPDFCard {
    DSGVOPDFCard(id: message.id, title: String(localized: "feat.settings.gdpr.card.unsent_message"), rows: [
        .init(label: String(localized: "feat.settings.gdpr.row.created"), value: dateTimeString(message.createdAt)),
        .init(label: String(localized: "feat.settings.gdpr.row.content"), value: message.content)
    ])
}

func unfinishedChatCard(_ chat: ExportedUnfinishedChat) -> DSGVOPDFCard {
    DSGVOPDFCard(id: "unfinished-chat", title: String(localized: "feat.settings.gdpr.card.unfinished_chat"), rows: [
        .init(
            label: String(localized: "feat.settings.gdpr.row.participants"),
            value: chat.participants.joined(separator: ", ")
        ),
        .init(label: String(localized: "feat.settings.gdpr.row.content"), value: chat.message)
    ])
}

func blubberChannelCard(_ channel: ExportedBlubberChannel, comments: [BlubberComment]) -> DSGVOPDFCard {
    let stored = comments.filter { $0.threadId == channel.id }
    let readMarker = channel.localVisitedAt.map(dateTimeString) ?? String(localized: "feat.settings.gdpr.value.never")
    return DSGVOPDFCard(id: channel.id, title: channel.name, rows: [
        .init(label: String(localized: "feat.settings.gdpr.row.kind"), value: blubberKindLabel(channel.contextType)),
        .init(label: String(localized: "feat.settings.gdpr.row.stored_comments"), value: String(stored.count)),
        .init(label: String(localized: "feat.settings.gdpr.row.read_marker"), value: readMarker)
    ])
}

func forumDiscussionCard(_ discussion: ForumDiscussion, postings: [ForumPosting], userId: String?) -> DSGVOPDFCard {
    let stored = postings.filter { $0.discussionId == discussion.id }
    let own = stored.filter { $0.author?.id == userId && userId != nil }
    return DSGVOPDFCard(id: discussion.id, title: discussion.title, rows: [
        .init(label: String(localized: "feat.settings.gdpr.row.created"), value: dateTimeString(discussion.mkdate)),
        .init(label: String(localized: "feat.settings.gdpr.row.stored_postings"), value: String(stored.count)),
        .init(label: String(localized: "feat.settings.gdpr.row.own_postings"), value: String(own.count))
    ])
}

func blubberKindLabel(_ kind: BlubberContextType) -> String {
    switch kind {
    case .public: String(localized: "feat.settings.gdpr.value.blubber.public")
    case .private: String(localized: "feat.settings.gdpr.value.blubber.private")
    case .course: String(localized: "feat.settings.gdpr.value.blubber.course")
    case .institute: String(localized: "feat.settings.gdpr.value.blubber.institute")
    }
}

/// A course the person signed up for on the website and this device is
/// still watching. The title is the one the catalogue showed that day.
func pendingEnrolmentCard(_ e: PendingEnrolment) -> DSGVOPDFCard {
    var rows: [DSGVOPDFRow] = [
        .init(label: String(localized: "feat.settings.gdpr.row.course_id"), value: e.courseId),
        .init(label: String(localized: "feat.settings.gdpr.row.enrolled_at"), value: dateTimeString(e.startedAt))
    ]
    if let checked = e.lastCheckedAt {
        rows.append(
            .init(label: String(localized: "feat.settings.gdpr.row.last_checked"), value: dateTimeString(checked))
        )
    }
    return DSGVOPDFCard(id: e.courseId, title: e.courseTitle, rows: rows)
}

func hiddenAuthorCard(_ author: ExportedHiddenAuthor) -> DSGVOPDFCard {
    DSGVOPDFCard(
        id: author.id,
        title: author.name ?? String(localized: "feat.settings.hidden_authors.unnamed"),
        rows: [
            .init(label: String(localized: "feat.settings.gdpr.row.user_id"), value: author.id),
            .init(label: String(localized: "feat.settings.gdpr.row.hidden_at"), value: dateTimeString(author.hiddenAt))
        ]
    )
}

/// Every switch the person has set. One row each, so the reader sees
/// the state of the app as well as its content.
func appSettingsCard(_ s: ExportedAppSettings) -> DSGVOPDFCard {
    var rows: [DSGVOPDFRow] = [
        .init(label: String(localized: "feat.settings.gdpr.row.appearance"), value: s.appearance),
        .init(
            label: String(localized: "feat.settings.gdpr.row.color_scheme"),
            value: s.colorSchemeId ?? String(localized: "feat.settings.gdpr.value.default")
        ),
        .init(label: String(localized: "feat.settings.gdpr.row.low_barrier"), value: yesNo(s.lowBarrierMode)),
        .init(label: String(localized: "feat.settings.gdpr.row.device_search"), value: yesNo(s.deviceSearchEnabled)),
        .init(
            label: String(localized: "feat.settings.gdpr.row.follow_language"),
            value: yesNo(s.followStudIpLanguage)
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.row.notifications"),
            value: yesNo(s.notificationsEnabled)
        ),
        .init(
            label: String(localized: "feat.settings.gdpr.row.background_sync"),
            value: yesNo(s.backgroundSyncEnabled)
        ),
        .init(label: String(localized: "feat.settings.gdpr.row.reminders"), value: yesNo(s.sessionRemindersEnabled))
    ]
    if s.sessionRemindersEnabled {
        rows.append(
            .init(
                label: String(localized: "feat.settings.gdpr.row.reminder_lead"),
                value: String(s.sessionReminderLeadMinutes)
            )
        )
    }
    rows.append(
        .init(
            label: String(localized: "feat.settings.gdpr.row.pinned_courses"),
            value: s.pinnedCourseIds.isEmpty
                ? String(localized: "feat.settings.gdpr.value.none")
                : s.pinnedCourseIds.joined(separator: ", ")
        )
    )
    rows.append(
        .init(
            label: String(localized: "feat.settings.gdpr.row.analytics"),
            value: s
                .matomoOptIn ? String(localized: "feat.settings.gdpr.value.analytics_on") :
                String(localized: "feat.settings.gdpr.value.analytics_off")
        )
    )
    return DSGVOPDFCard(
        id: "app-settings",
        title: String(localized: "feat.settings.gdpr.card.settings.title"),
        rows: rows
    )
}

/// A switch as the export prints it.
func yesNo(_ value: Bool) -> String {
    value
        ? String(localized: "feat.settings.gdpr.value.yes")
        : String(localized: "feat.settings.gdpr.value.no")
}

// MARK: - Formatting Helpers

let dateTimeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale.autoupdatingCurrent
    f.dateStyle = .medium
    f.timeStyle = .short
    return f
}()

func dateTimeString(_ d: Date) -> String {
    dateTimeFormatter.string(from: d)
}

// swiftlint:enable line_length
