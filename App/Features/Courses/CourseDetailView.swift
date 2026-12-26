// CourseDetailView.swift
// App / Features / Courses
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Detail page of a course: head in the course colour (opens the
// description), the next session attached below it, a preview of the
// schedule plan, then destination tiles for lecturers, participants,
// files and announcements, the course chat, and the remaining tools.
// The lists behind the tiles live on their own pages
// (`CourseDetailPages.swift`); the host pushes them.

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct CourseDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.studIpWebLogin) private var webLogin
    @Environment(\.studAppPinnedNow) private var pinnedNow

    @Bindable var viewModel: CourseDetailViewModel

    /// Files tile → folder list of this course.
    var onOpenCourseFiles: ((_ courseTitle: String) -> Void)?

    /// Course head → full ``CourseDescriptionView``.
    var onOpenDescription: ((_ courseTitle: String, _ descriptionPlain: String) -> Void)?

    /// Schedule-plan block → ``CourseSchedulePlanView``.
    var onOpenCourseSchedulePlan: ((_ courseId: String, _ courseTitle: String) -> Void)?

    /// Lecturers tile → lecturer page.
    var onOpenLecturers: (() -> Void)?

    /// Participants tile (lecturers of the course only) → participant page.
    var onOpenParticipants: (() -> Void)?

    /// Announcements tile → announcement page of the course.
    var onOpenAnnouncements: (() -> Void)?

    /// Forum tile → native forum page of the course (new since Stud.IP 6.1).
    /// `nil` keeps the forum tile a plain web link.
    var onOpenForum: ((_ courseTitle: String) -> Void)?

    /// Menu → colour of the course.
    var onChangeColor: (() -> Void)?

    /// Fired once when the page appears, for a privacy-safe screen view
    /// (no course id, no PII). `nil` in previews.
    var onViewed: (() -> Void)?

    /// Course chat tile, host-injected; renders nothing unless the chat
    /// widget is active and the course has a channel.
    var blubberCard: AnyView?

    /// Courseware card, host-injected; renders nothing until the
    /// course is known to have a unit the person may open.
    var coursewareCard: AnyView?

    /// Whether the app's own Courseware card is drawn; the web tile for
    /// Courseware stays out while it is.
    @State private var showsCoursewareCard = false

    /// Pinned state for the menu entry, read on appear.
    @State private var isPinned: Bool = false

    /// The arrangement of this course's cards, read on appear and after
    /// every change in the sheet.
    @State private var layout: CourseCardLayout = .appDefault

    /// Whether this visit to the course has been counted.
    @State private var wasViewed = false

    /// Whether the sheet for arranging the cards is up.
    @State private var isArrangingCards = false

    var body: some View {
        StudAppContent(
            leading: {
                StudAppBackButton(
                    title: "feat.courses.detail.back.title",
                    a11yLabel: "feat.courses.detail.back.a11y_label",
                    action: { self.dismiss() }
                )
            },
            trailing: { self.actionMenu }
        ) {
            switch self.viewModel.viewState {
            case .loading:
                StudAppLoadingIndicator(
                    title: "feat.courses.detail.loading.message",
                    a11yLabel: "feat.courses.detail.loading.a11y_label"
                )
            case let .loaded(course, semester):
                self.loadedContent(course: course, semester: semester)
            case .notFound:
                StudAppEmptyState(
                    systemImage: "questionmark.folder",
                    title: "feat.courses.detail.notfound.title",
                    description: "feat.courses.detail.notfound.description"
                )
            case let .error(message):
                StudAppErrorState(
                    title: "feat.courses.detail.error.title",
                    message: LocalizedStringResource(String.LocalizationValue(message)),
                    retry: .init("feat.courses.detail.error.retry") {
                        await self.viewModel.load()
                    }
                )
            }
        }
        // Pull-to-refresh keeps a loaded course on screen.
        .refreshable {
            await self.viewModel.refresh()
        }
        .task {
            // Runs again on every return from a page opened here.
            if self.wasViewed == false { self.onViewed?() }
            self.wasViewed = true
            self.refreshLayout()
            await self.viewModel.load()
            self.refreshPinnedState()
        }
        .onReceive(NotificationCenter.default.publisher(for: CourseLayoutRepository.didChangeNotification)) { _ in
            self.refreshLayout()
        }
        .sheet(isPresented: self.$isArrangingCards) {
            if case let .loaded(course, _) = self.viewModel.viewState {
                CourseCardsSheet(
                    courseId: self.viewModel.courseId,
                    catalogue: self.catalogue(course: course),
                    onDismiss: { self.isArrangingCards = false }
                )
            }
        }
        // Handoff advertises the open course once it is loaded.
        .handoffActivity(self.currentHandoffActivity, for: .course)
    }

    private func refreshLayout() {
        self.layout = CourseLayoutRepository.shared.effectiveLayout(courseId: self.viewModel.courseId)
    }

    private func refreshPinnedState() {
        guard case let .loaded(course, _) = self.viewModel.viewState else { return }
        self.isPinned = PinnedCoursesRepository.shared.pinned().contains(course.id)
    }

    private var currentHandoffActivity: HandoffActivity? {
        guard case let .loaded(course, _) = self.viewModel.viewState else { return nil }
        return HandoffActivity(category: .course, id: course.id, displayTitle: course.displayTitle)
    }

    // MARK: - Menu

    @ViewBuilder private var actionMenu: some View {
        if case let .loaded(course, _) = self.viewModel.viewState {
            StudAppHeaderActionMenu {
                Button {
                    self.togglePin(course)
                } label: {
                    Label(
                        self.isPinned
                            ? "feat.courses.detail.pin.unpin.a11y_label"
                            : "feat.courses.detail.pin.pin.a11y_label",
                        systemImage: self.isPinned ? "pin.slash" : "pin"
                    )
                }
                if let onChangeColor {
                    Button(action: onChangeColor) {
                        Label("feat.courses.color.menu", systemImage: "paintpalette")
                    }
                    .accessibilityIdentifier("course.detail.menu.color")
                }
                Button {
                    self.isArrangingCards = true
                } label: {
                    Label("feat.courses.detail.cards.menu", systemImage: "rectangle.stack")
                }
                .accessibilityIdentifier("course.detail.menu.cards")
            }
        }
    }

    private func togglePin(_ course: Course) {
        if self.isPinned {
            PinnedCoursesRepository.shared.unpin(course.id)
        } else {
            PinnedCoursesRepository.shared.pin(course.id)
        }
        self.isPinned = PinnedCoursesRepository.shared.pinned().contains(course.id)
    }

    // MARK: - Content

    /// `StudAppContent` wraps this in a ScrollView + VStack with
    /// `Spacing.l` between children.
    ///
    /// The head and the next session are fixed; everything below is the
    /// person's arrangement, in their order and without the cards they
    /// switched off.
    @ViewBuilder
    private func loadedContent(course: Course, semester: Semester?) -> some View {
        VStack(spacing: 0) {
            self.head(course: course, semester: semester)
            if let next = self.nextSessionSplit.next {
                self.nextSession(next, colorGroup: course.colorGroup)
            }
        }

        ForEach(self.layout.visible(in: self.catalogue(course: course)), id: \.self) { slot in
            self.card(slot, course: course)
        }
    }

    /// The cards this course can fill. A card without its ground – no
    /// description, no chat channel, not teaching the course – is not part
    /// of the arrangement, so it appears neither here nor in the sheet.
    private func catalogue(course: Course) -> [CourseCardSlot] {
        CourseCardCatalogue.slots(
            hasDescription: course.descriptionPlain.isEmpty == false,
            hasAnnouncements: self.viewModel.hasAnnouncements,
            isLecturer: self.viewModel.isLecturer,
            hasFiles: self.viewModel.hasFiles,
            // The host hands the page a chat card for every course, so the
            // institution decides, not the card.
            hasBlubber: self.viewModel.hasBlubber && self.blubberCard != nil
        )
    }

    @ViewBuilder
    private func card(_ slot: CourseCardSlot, course: Course) -> some View {
        switch slot {
        case .description:
            self.descriptionBlock(course: course)
        case .schedulePlan:
            self.schedulePlanBlock(course: course)
        case .announcements:
            self.announcementsBlock
        case .lecturers:
            self.lecturersBlock
        case .participants:
            self.participantsBlock
        case .files:
            self.filesBlock(course: course)
        case .blubber:
            self.blubberCard
        case .tools:
            self.toolsSection(course: course)
        }
    }

    private func head(course: Course, semester: Semester?) -> some View {
        let lecturers = self.viewModel.dozenten.map(\.formattedName).joined(separator: ", ")
        let meta = [lecturers, semester?.title ?? "", course.location ?? ""]
            .filter { $0.isEmpty == false }
            .joined(separator: " · ")
        return StudAppCourseHead(
            kind: Self.courseTypeLabel(for: course.courseType),
            title: course.displayTitle,
            meta: meta,
            colorGroup: course.colorGroup,
            descriptionLabel: "feat.courses.detail.widget.description.title",
            roundsBottom: self.nextSessionSplit.next == nil,
            // The description has a card of its own, which the person can
            // move or switch off; a second way into it from the head would
            // quietly survive switching that card off.
            onOpenDescription: nil
        )
        .accessibilityIdentifier("course.detail.head")
    }

    private func nextSession(_ event: Event, colorGroup: Int?) -> some View {
        StudAppNextSessionStrip(
            label: "feat.courses.detail.next_session",
            when: SessionTiming.whenText(for: event, now: self.pinnedNow ?? Date()),
            date: self.dateLine(for: event),
            colorGroup: colorGroup
        ) {
            EventPlaceView(event: event)
        }
    }

    /// Time range, with the day in front unless the session is today.
    private func dateLine(for event: Event) -> String {
        let range = StudAppTimeFormat.clockRange(from: event.start, to: event.end)
        guard Calendar.current.isDate(event.start, inSameDayAs: self.pinnedNow ?? Date()) == false else {
            return range
        }
        return SessionTiming.dayFormatter.string(from: event.start) + " · " + range
    }

    /// The next session that takes place, and the other upcoming ones.
    private var nextSessionSplit: (next: Event?, others: [Event]) {
        Event.splitNextSession(self.viewModel.upcomingEvents)
    }

    /// The sessions after the next one; the whole block opens the plan.
    private func schedulePlanBlock(course: Course) -> some View {
        let later = self.nextSessionSplit.others
        return WidgetCard(
            title: "feat.courses.detail.widget.schedule_plan.title",
            onTap: self.onOpenCourseSchedulePlan.map { handler in
                { handler(course.id, course.displayTitle) }
            }
        ) {
            if later.isEmpty {
                Text(
                    self.viewModel.upcomingEvents.isEmpty
                        ? "feat.courses.detail.widget.schedule_plan.empty"
                        : "feat.courses.detail.widget.schedule_plan.no_more"
                )
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    ForEach(Array(later.enumerated()), id: \.element.id) { index, event in
                        if index > 0 { Divider() }
                        CourseDetailEventWidgetRow(event: event, colorGroup: course.colorGroup)
                    }
                }
            }
        }
        .accessibilityHint(Text("feat.courses.detail.widget.schedule_plan.a11y_hint"))
    }

    /// The course's description, as far as it fits; the card opens the
    /// whole text.
    private func descriptionBlock(course: Course) -> some View {
        WidgetCard(
            title: "feat.courses.detail.widget.description.title",
            onTap: { self.onOpenDescription?(course.displayTitle, course.descriptionPlain) }
        ) {
            Text(verbatim: course.descriptionPlain)
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("course.detail.card.description")
    }

    /// The course's announcements, newest first.
    private var announcementsBlock: some View {
        WidgetCard(
            title: "feat.courses.detail.widget.announcements.title",
            badge: self.viewModel.announcements.isEmpty ? nil : String(self.viewModel.announcements.count),
            onTap: self.onOpenAnnouncements
        ) {
            if self.viewModel.announcements.isEmpty {
                Text("feat.courses.detail.widget.announcements.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(
                        Array(self.viewModel.announcements.prefix(3).enumerated()),
                        id: \.element.id
                    ) { index, announcement in
                        if index > 0 { Divider() }
                        Text(verbatim: announcement.topic)
                            .font(StudAppFont.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .accessibilityIdentifier("course.detail.card.announcements")
    }

    /// Who teaches the course.
    private var lecturersBlock: some View {
        let people = self.viewModel.dozenten + self.viewModel.tutoren
        return WidgetCard(
            title: "feat.courses.detail.widget.lecturers.title",
            badge: people.isEmpty ? nil : String(people.count),
            onTap: self.onOpenLecturers
        ) {
            if people.isEmpty {
                Text("feat.courses.detail.widget.lecturers.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
            } else {
                Text(verbatim: people.prefix(4).map(\.formattedName).joined(separator: ", "))
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("course.detail.card.lecturers")
    }

    /// How many people take part – only for the people teaching the course.
    private var participantsBlock: some View {
        WidgetCard(
            title: "feat.courses.participants.section.title",
            badge: self.viewModel.participantCount.map(String.init),
            onTap: self.onOpenParticipants
        ) {
            Text("feat.courses.detail.widget.participants.body")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .accessibilityIdentifier("course.detail.card.participants")
    }

    /// The course's files.
    private func filesBlock(course: Course) -> some View {
        WidgetCard(
            title: "feat.courses.detail.widget.files.title",
            onTap: { self.onOpenCourseFiles?(course.displayTitle) }
        ) {
            Text("feat.courses.detail.widget.files.body")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .accessibilityIdentifier("course.detail.card.files")
    }

    /// The course's tools: the app's own Courseware where the course has
    /// one, and a tile per tool that opens it in Stud.IP. The Courseware
    /// web tile only shows while the app's own card is not drawn.
    private func toolsSection(course: Course) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            StudAppSectionHeading("feat.courses.detail.widget.tools.title")
                .padding(.horizontal, Spacing.xs)
            StudAppTileGrid { self.webToolTiles(course: course) }
            if let coursewareCard = self.coursewareCard {
                coursewareCard.padding(.top, Spacing.xs)
            }
            self.toolsFooter.padding(.top, Spacing.xs)
        }
        .onPreferenceChange(CoursewareCardShownKey.self) { self.showsCoursewareCard = $0 }
        .accessibilityIdentifier("course.detail.card.tools")
    }

    /// The course's remaining tools, each opening in Stud.IP's web
    /// interface. Which tools a course has switched on cannot be read
    /// reliably, so all of them are offered; the web page names a missing
    /// one itself.
    @ViewBuilder
    private func webToolTiles(course: Course) -> some View {
        if let root = self.viewModel.studIpWebUrl {
            if self.viewModel.hasForum {
                self.forumTile(course: course, root: root)
            }
            self.webTile("feat.courses.detail.tool.wiki", symbol: .wiki, id: "wiki", path: "wiki/page", root: root)
            if !self.showsCoursewareCard {
                self.webTile(
                    "feat.courses.detail.tool.courseware",
                    symbol: .courseware,
                    id: "courseware",
                    path: "courseware/",
                    root: root
                )
            }
        }
    }

    /// The way into the course's forum. From Stud.IP 6.1 on it opens the
    /// app's own page, which offers the web forum itself when the API denies
    /// the read route. Older versions have no such route, so the tile is a
    /// plain web link there.
    @ViewBuilder
    private func forumTile(course: Course, root: URL) -> some View {
        if let onOpenForum, ForumWebPage.hasRedesignedForum(self.viewModel.studipVersion) {
            self.tile("feat.courses.detail.tool.forum", symbol: .forum, badge: nil, id: "forum") {
                onOpenForum(course.displayTitle)
            }
        } else {
            self.webTile(
                "feat.courses.detail.tool.forum",
                symbol: .forum,
                id: "forum",
                path: ForumWebPage.path(studipVersion: self.viewModel.studipVersion),
                root: root
            )
        }
    }

    private func webTile(
        _ title: LocalizedStringKey,
        symbol: StudAppSymbol,
        id: String,
        path: String,
        root: URL
    ) -> some View {
        let url = SiteURLs.coursePage(path, courseId: self.viewModel.courseId, below: root)
        return self.tile(title, symbol: symbol, badge: nil, id: id) {
            if let url { self.openStudIpWeb(url) }
        }
    }

    private var openStudIpWeb: OpenStudIpWebAction {
        OpenStudIpWebAction(login: self.webLogin, openURL: self.openURL)
    }

    private func tile(
        _ title: LocalizedStringKey,
        symbol: StudAppSymbol,
        badge: String?,
        id: String,
        action: (() -> Void)?
    ) -> some View {
        Button { action?() } label: {
            StudAppTargetTile(title: title, symbol: .studApp(symbol), badge: badge)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("course.detail.tile.\(id)")
    }

    /// Tools the app does not show yet stay reachable in the browser.
    /// Per-course tool detection is not reliable on Stud.IP 6.2 (module
    /// routes answer `200` with the module off), so the block stays
    /// generic and links to the org's Stud.IP web root; the web session
    /// does not share the app's token.
    ///
    /// Carries no heading of its own – it closes the tools section, which
    /// already has one.
    private var toolsFooter: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("feat.courses.detail.widget.tools.body")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let studIpWeb = self.viewModel.studIpWebUrl {
                // Opens in the default browser (not in-app), signed in by
                // a one-time ticket where the site offers one; the
                // bearer token never touches the URL.
                Button { self.openStudIpWeb(studIpWeb) } label: {
                    HStack(spacing: Spacing.s) {
                        Image(systemName: "arrow.up.right.square")
                            .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                            .accessibilityHidden(true)
                        Text("feat.courses.detail.widget.tools.cta")
                            .font(StudAppFont.subheadline.weight(.semibold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(StudAppColor.accentOnSoft)
                    .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isLink)
                .accessibilityHint(Text("feat.courses.detail.widget.tools.cta.a11y_hint"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.m)
        .padding(.horizontal, Spacing.l)
        .studAppAuroraRim()
    }

    /// Stud.IP `sem_types` (1=lecture … 7=other). The domain carries the
    /// raw value; translating it is a localization concern.
    static func courseTypeLabel(for type: Int) -> String? {
        switch type {
        case 1: String(localized: "feat.courses.detail.type.vorlesung")
        case 2: String(localized: "feat.courses.detail.type.seminar")
        case 3: String(localized: "feat.courses.detail.type.uebung")
        case 4: String(localized: "feat.courses.detail.type.praktikum")
        case 5: String(localized: "feat.courses.detail.type.colloquium")
        case 6: String(localized: "feat.courses.detail.type.forschungsgruppe")
        case 7: String(localized: "feat.courses.detail.type.sonstige")
        default: nil
        }
    }
}
