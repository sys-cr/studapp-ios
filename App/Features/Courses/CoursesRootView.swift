//
//  CoursesRootView.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Feature root view: Courses.
//
//  `NavigationStack(path:)` with an externally held ``CoursesNavTarget``
//  path. Three push destinations:
//    - `.detail(courseId)` – course detail
//    - `.subfolder(folderId, folderName)` – folder drill-down from the
//      files widget below the course detail
//    - `.eventDetail(event)` – event detail from the events widget
//      below the course detail
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Sub-view-mode for the Veranstaltungen-Tab. Student / tutor see the
/// segmented picker between the two; lecturer (`dozent`) sees only
/// the enrolment view – admin tasks live in the Stud.IP web UI.
enum CoursesViewMode: Hashable {
    /// Default: courses the user is enrolled in for the chosen
    /// semester. Backed by `CoursesViewModel`.
    case enrolled
    /// Browse the institution's full course catalogue ("Vorlesungs-
    /// verzeichnis"): tree navigation, search, join. Backed by
    /// `CourseCatalogueViewModel`. Hidden for `dozent` and on a site that
    /// switches `courseCatalogue` off.
    case catalogue
}

struct CoursesRootView: View {
    @Bindable var viewModel: CoursesViewModel
    @Binding var path: [CoursesNavTarget]
    let dependencies: AppDependencies
    /// Host course pictures may come from (the Stud.IP instance).
    let pictureHost: String

    /// Active sub-tab. Default `.enrolled` so the user lands on their
    /// own courses – the catalogue is the secondary path.
    @State private var viewMode: CoursesViewMode = .enrolled

    /// Course whose colour is being picked from the list.
    @State private var colorItem: CourseListItem?

    /// Role gate + catalogue view model with its providers.
    @State private var rootModel: CoursesRootModel

    /// Resolves a tapped file into the preview sheet; the sheet runs the
    /// download itself.
    @State private var filePreview: FilePreviewResolver

    init(
        viewModel: CoursesViewModel,
        path: Binding<[CoursesNavTarget]>,
        dependencies: AppDependencies,
        pictureHost: String
    ) {
        self.viewModel = viewModel
        self._path = path
        self.dependencies = dependencies
        self.pictureHost = pictureHost
        self._rootModel = State(initialValue: CoursesRootModel(dependencies: dependencies))
        self._filePreview = State(initialValue: FilePreviewResolver(
            sessionStateRepository: dependencies.sessionStateRepository
        ))
    }

    var body: some View {
        NavigationStack(path: self.$path) {
            VStack(spacing: 0) {
                if self.rootModel.showsViewModePicker {
                    self.viewModePicker
                    Divider()
                }
                self.content
            }
            .navigationDestination(for: CoursesNavTarget.self) { target in
                CoursesNavDestination(
                    target: target,
                    dependencies: self.dependencies,
                    onAppendPath: { self.path.append($0) },
                    onOpenDiscussion: { discussion in
                        let webForumURL = await self.rootModel.webForumURL(courseId: discussion.courseId)
                        self.path.append(.courseForumDiscussion(discussion: discussion, webForumURL: webForumURL))
                    },
                    onSelectFile: self.filePreview.open(_:)
                )
            }
            .studAppMainNavBar(title: "tab.courses.title")
        }
        .sheet(item: self.$colorItem) { item in
            CourseColorSheet(courseTitle: item.title, selected: item.colorGroup) { group in
                try await self.viewModel.changeColor(of: item.id, to: group)
            }
        }
        .task {
            // Wire the catalogue providers eagerly: `onChange` below never
            // observes the initial semester list, so a list that was
            // already populated on mount would otherwise leave the
            // catalogue without providers.
            self.rootModel.bootstrapCatalogue(with: self.viewModel.availableSemesters)
            await self.dependencies.matomoClient.track(.coursesListViewed)
            await self.rootModel.loadAvailability()
            await self.viewModel.loadCourses()
            await self.rootModel.loadRole()
        }
        .onChange(of: self.viewModel.availableSemesters) { _, newValue in
            // Refresh the catalogue's semester list once the enrolment
            // view model has fetched it.
            self.rootModel.bootstrapCatalogue(with: newValue)
        }
        .filePreviewPresentation(
            self.filePreview,
            downloadService: self.dependencies.fileDownloadService
        )
    }

    // MARK: - View-mode picker

    private var viewModePicker: some View {
        Picker(selection: self.$viewMode) {
            Text("feat.courses.viewmode.enrolled.title")
                .tag(CoursesViewMode.enrolled)
                .accessibilityLabel(Text("feat.courses.viewmode.enrolled.a11y_label"))
            Text("feat.courses.viewmode.catalogue.title")
                .tag(CoursesViewMode.catalogue)
                .accessibilityLabel(Text("feat.courses.viewmode.catalogue.a11y_label"))
        } label: {
            Text("feat.courses.viewmode.picker.a11y_label")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch self.rootModel.effectiveViewMode(self.viewMode) {
        case .enrolled:
            CoursesView(
                state: self.viewModel.viewState,
                searchText: self.$viewModel.searchText,
                semesters: self.viewModel.availableSemesters,
                selectedSemesterId: self.viewModel.selectedSemesterId,
                onSelect: { item in
                    self.path.append(.detail(courseId: item.id))
                },
                onChangeColor: { self.colorItem = $0 },
                pictures: CoursePictureSource(
                    loader: self.dependencies.remoteImageLoader,
                    allowedHost: self.pictureHost
                ),
                lecturerNames: self.viewModel.lecturerSearch.names,
                onOpenForums: self.rootModel.isForumOverviewAvailable
                    ? { self.path.append(.forumOverview) }
                    : nil,
                onSearch: { query, courseIds in
                    self.viewModel.lecturerSearch.search(query, in: courseIds)
                },
                onSelectSemester: { id in
                    await self.viewModel.selectSemester(id)
                },
                onRetry: {
                    await self.viewModel.loadCourses()
                }
            )
            .refreshable {
                await self.viewModel.loadCourses()
            }
        case .catalogue:
            CourseCatalogueView(
                viewModel: self.rootModel.catalogueViewModel,
                onSelectCourse: { courseId in
                    self.path.append(.catalogueDetail(courseId: courseId))
                }
            )
        }
    }
}

// MARK: - Destinations

/// Dedicated view per destination so that the `@ViewBuilder` body is
/// not broken up by imperative code.
private struct CoursesNavDestination: View {
    let target: CoursesNavTarget
    let dependencies: AppDependencies
    let onAppendPath: (CoursesNavTarget) -> Void
    /// Opens a discussion of any course, with that course's web forum.
    let onOpenDiscussion: (ForumDiscussion) async -> Void
    let onSelectFile: (FileRef) -> Void

    var body: some View {
        // IMPORTANT: the view models are held in `@State` inside their
        // own subviews – otherwise every `body` re-render (e.g. during
        // the tab-switch + push animation) creates a **fresh** VM that
        // reloads from scratch (`loadWidgets` API calls). The
        // noticeably long cross-tab jump "schedule → course detail"
        // traced back to exactly this antipattern.
        switch self.target {
        case let .detail(courseId):
            CourseDetailDestination(
                courseId: courseId,
                dependencies: self.dependencies,
                onOpenCourseFiles: { courseTitle in
                    self.onAppendPath(.courseRoot(courseId: courseId, courseTitle: courseTitle))
                },
                onOpenDescription: { courseTitle, descriptionPlain in
                    self.onAppendPath(.courseDescription(
                        courseTitle: courseTitle,
                        descriptionPlain: descriptionPlain
                    ))
                },
                onOpenCourseSchedulePlan: { id, courseTitle in
                    self.onAppendPath(.courseSchedulePlan(
                        courseId: id,
                        courseTitle: courseTitle
                    ))
                },
                onOpenForum: { courseTitle, webForumURL in
                    self.onAppendPath(.courseForum(
                        courseId: courseId,
                        courseTitle: courseTitle,
                        webForumURL: webForumURL
                    ))
                }
            )
        case let .courseDescription(courseTitle, descriptionPlain):
            CourseDescriptionView(
                courseTitle: courseTitle,
                descriptionPlain: descriptionPlain
            )
        case let .courseRoot(courseId, courseTitle):
            self.folderTree(source: .courseRoot(courseId: courseId), title: courseTitle)
        case let .subfolder(folderId, folderName):
            self.folderTree(source: .subfolder(folderId: folderId), title: folderName)
        case let .eventDetail(event):
            EventDetailView(event: event)
        case let .courseSchedulePlan(courseId, courseTitle):
            CourseSchedulePlanDestination(
                courseId: courseId,
                courseTitle: courseTitle,
                dependencies: self.dependencies,
                onSelectEvent: { event in
                    self.onAppendPath(.eventDetail(event))
                }
            )
        case let .catalogueDetail(courseId):
            CatalogueCourseDetailView(
                courseId: courseId,
                dependencies: self.dependencies
            )
        case let .courseForum(courseId, _, webForumURL):
            CourseForumDestination(
                courseId: courseId,
                dependencies: self.dependencies,
                webForumURL: webForumURL,
                onSelect: { discussion in
                    self.onAppendPath(.courseForumDiscussion(
                        discussion: discussion,
                        webForumURL: webForumURL
                    ))
                }
            )
        case .forumOverview:
            ForumOverviewDestination(dependencies: self.dependencies) { discussion in
                Task { await self.onOpenDiscussion(discussion) }
            }
        case let .courseForumDiscussion(discussion, webForumURL):
            CourseForumDiscussionDestination(
                discussion: discussion,
                dependencies: self.dependencies,
                webForumURL: webForumURL
            )
        }
    }

    /// Browse-only folder level inside the course detail drill-down.
    private func folderTree(source: FolderSource, title: String) -> some View {
        FolderTreeScreen(
            source: source,
            dependencies: self.dependencies,
            uploads: nil,
            navigationTitle: title,
            onSelectFolder: { folder in
                self.onAppendPath(.subfolder(folderId: folder.id, folderName: folder.displayName))
            },
            onSelectFile: self.onSelectFile
        )
    }
}

// MARK: - Destination wrappers (VM in @State, stable across body re-renders)

/// Holds the ``CourseSchedulePlanViewModel`` in `@State`: the view loads it
/// once, so a new one would show the loading state for good.
private struct CourseSchedulePlanDestination: View {
    let courseTitle: String
    let onSelectEvent: (Event) -> Void

    @State private var viewModel: CourseSchedulePlanViewModel

    init(
        courseId: String,
        courseTitle: String,
        dependencies: AppDependencies,
        onSelectEvent: @escaping (Event) -> Void
    ) {
        self.courseTitle = courseTitle
        self.onSelectEvent = onSelectEvent
        self._viewModel = State(initialValue: CourseSchedulePlanViewModel(
            courseId: courseId,
            eventRepository: dependencies.eventRepository,
            eventSyncService: dependencies.eventSyncService,
            sessionStateRepository: dependencies.sessionStateRepository
        ))
    }

    var body: some View {
        CourseSchedulePlanView(
            viewModel: self.viewModel,
            onSelectEvent: self.onSelectEvent,
            courseTitle: self.courseTitle
        )
    }
}

/// Holds the ``ForumDiscussionsViewModel`` in `@State` so the forum list is
/// loaded once per push, not on every body re-render.
private struct CourseForumDestination: View {
    let courseId: String
    let dependencies: AppDependencies
    let webForumURL: URL?
    let onSelect: (ForumDiscussion) -> Void

    @State private var viewModel: ForumDiscussionsViewModel

    init(
        courseId: String,
        dependencies: AppDependencies,
        webForumURL: URL?,
        onSelect: @escaping (ForumDiscussion) -> Void
    ) {
        self.courseId = courseId
        self.dependencies = dependencies
        self.webForumURL = webForumURL
        self.onSelect = onSelect
        self._viewModel = State(initialValue: ForumDiscussionsViewModel(
            courseId: courseId,
            repository: dependencies.forumDiscussionRepository,
            postingRepository: dependencies.forumPostingRepository,
            syncService: dependencies.forumSyncService,
            sessionStateRepository: dependencies.sessionStateRepository
        ))
    }

    var body: some View {
        ForumDiscussionsView(
            viewModel: self.viewModel,
            onSelect: self.onSelect,
            webForumURL: self.webForumURL
        )
    }
}

/// Holds the ``ForumOverviewViewModel`` in `@State`, so coming back from a
/// discussion finds the list as it was.
private struct ForumOverviewDestination: View {
    let onSelect: (ForumDiscussion) -> Void

    @State private var viewModel: ForumOverviewViewModel

    init(dependencies: AppDependencies, onSelect: @escaping (ForumDiscussion) -> Void) {
        self.onSelect = onSelect
        self._viewModel = State(initialValue: ForumOverviewViewModel(
            source: ForumOverviewSource(dependencies: dependencies)
        ))
    }

    var body: some View {
        ForumOverviewView(viewModel: self.viewModel, onSelect: self.onSelect)
    }
}

/// Holds the ``ForumDiscussionViewModel`` in `@State` so the postings (and
/// the typed reply draft) survive body re-renders of the parent.
private struct CourseForumDiscussionDestination: View {
    let discussion: ForumDiscussion
    let dependencies: AppDependencies
    let webForumURL: URL?

    @State private var viewModel: ForumDiscussionViewModel

    init(discussion: ForumDiscussion, dependencies: AppDependencies, webForumURL: URL?) {
        self.discussion = discussion
        self.dependencies = dependencies
        self.webForumURL = webForumURL
        self._viewModel = State(initialValue: ForumDiscussionViewModel(
            discussion: discussion,
            repository: dependencies.forumPostingRepository,
            syncService: dependencies.forumSyncService,
            sessionStateRepository: dependencies.sessionStateRepository,
            drafts: UnsentDrafts.forum
        ))
    }

    var body: some View {
        ForumDiscussionView(viewModel: self.viewModel, webForumURL: self.webForumURL)
    }
}

/// Holds the ``CourseDetailViewModel`` in `@State` so it is created
/// **once** per push and not on every body re-render of the parent view.
private struct CourseDetailDestination: View {
    let dependencies: AppDependencies
    let courseId: String
    let onOpenCourseFiles: (String) -> Void
    let onOpenDescription: (String, String) -> Void
    let onOpenCourseSchedulePlan: (String, String) -> Void
    let onOpenForum: (String, URL?) -> Void

    @State private var viewModel: CourseDetailViewModel

    /// Active contact-lecturer composer sheet. `nil` means closed.
    /// Owning the state here (rather than inside `CourseDetailView`)
    /// keeps the view free of dependency wiring – the destination
    /// already has `AppDependencies` for VM construction, so it's
    /// the natural place to build the composer too.
    @State private var contactComposerVM: MessageComposerViewModel?

    /// Lecturer announcement composer, launched
    /// from the announcements page's "create" action.
    @State private var announcementComposerVM: LecturerComposerViewModel?

    /// Page behind a destination tile, pushed on the same stack.
    @State private var page: CourseDetailPage?

    @State private var showingColor = false

    /// Students write to lecturers; the course's own lecturers do not.
    private var contactAction: ((UserSummary) -> Void)? {
        guard self.viewModel.isLecturer == false else { return nil }
        return { lecturer in self.contactLecturer(lecturer) }
    }

    /// Only the course's lecturers write announcements.
    private var createAnnouncementAction: (() -> Void)? {
        guard self.viewModel.isLecturer else { return nil }
        return { self.startAnnouncementComposer() }
    }

    /// Tutors and lecturers of the course edit and delete its
    /// announcements; Stud.IP decides each request in the end.
    private var announcementEditing: AnnouncementEditingContext? {
        guard self.viewModel.isLecturer, case let .loaded(course, _) = self.viewModel.viewState else { return nil }
        return AnnouncementEditingContext(
            editor: LecturerAnnouncementEditor(
                remote: self.dependencies.lecturerCommunicationRepository,
                cache: self.dependencies.announcementRepository
            ),
            orgId: course.orgId,
            courseId: course.id,
            courseTitle: course.displayTitle
        )
    }

    /// The course's web forum, built like the web tool tile, for the native
    /// forum page's fallback when the API denies the read route.
    private var forumWebURL: URL? {
        guard let root = self.viewModel.studIpWebUrl else { return nil }
        return ForumWebPage.url(
            courseId: self.courseId, below: root, studipVersion: self.viewModel.studipVersion
        )
    }

    private func contactLecturer(_ lecturer: UserSummary) {
        self.contactComposerVM = MessageComposerViewModel(
            factory: self.dependencies.jsonApiClientFactory,
            sessionRepository: self.dependencies.sessionStateRepository,
            userSearchRepository: self.dependencies.userSearchRepository,
            presetRecipient: lecturer
        )
    }

    init(
        courseId: String,
        dependencies: AppDependencies,
        onOpenCourseFiles: @escaping (String) -> Void,
        onOpenDescription: @escaping (String, String) -> Void,
        onOpenCourseSchedulePlan: @escaping (String, String) -> Void,
        onOpenForum: @escaping (String, URL?) -> Void
    ) {
        self.dependencies = dependencies
        self.courseId = courseId
        self.onOpenCourseFiles = onOpenCourseFiles
        self.onOpenDescription = onOpenDescription
        self.onOpenCourseSchedulePlan = onOpenCourseSchedulePlan
        self.onOpenForum = onOpenForum
        self._viewModel = State(initialValue: CourseDetailViewModel(
            courseId: courseId,
            courseRepository: dependencies.courseRepository,
            semesterRepository: dependencies.semesterRepository,
            eventRepository: dependencies.eventRepository,
            eventSyncService: dependencies.eventSyncService,
            jsonApiClientFactory: dependencies.jsonApiClientFactory,
            sessionStateRepository: dependencies.sessionStateRepository,
            announcementRepository: dependencies.announcementRepository,
            announcementSyncService: dependencies.announcementSyncService
        ))
    }

    var body: some View {
        CourseDetailView(
            viewModel: self.viewModel,
            onOpenCourseFiles: self.onOpenCourseFiles,
            onOpenDescription: self.onOpenDescription,
            onOpenCourseSchedulePlan: self.onOpenCourseSchedulePlan,
            onOpenLecturers: { self.page = .lecturers },
            onOpenParticipants: { self.page = .participants },
            onOpenAnnouncements: { self.page = .announcements },
            onOpenForum: { courseTitle in self.onOpenForum(courseTitle, self.forumWebURL) },
            onChangeColor: { self.showingColor = true },
            onViewed: { [matomo = self.dependencies.matomoClient] in
                Task { await matomo.track(.coursesDetailViewed) }
            },
            blubberCard: AnyView(
                BlubberCourseCard(courseId: self.courseId, dependencies: self.dependencies)
                    .id("blubber-\(self.courseId)")
            ),
            coursewareCard: AnyView(
                CoursewareCourseCard(courseId: self.courseId, dependencies: self.dependencies) { entry in
                    self.page = .courseware(entry)
                }
                .id("courseware-\(self.courseId)")
            )
        )
        // The pages read this view model, so they need no second load.
        .navigationDestination(item: self.$page) { page in
            switch page {
            case .lecturers:
                CourseLecturersPage(
                    dozenten: self.viewModel.dozenten,
                    tutoren: self.viewModel.tutoren,
                    onContact: self.contactAction
                )
            case .participants:
                CourseParticipantsPage(dependencies: self.dependencies, courseId: self.courseId)
            case .announcements:
                CourseAnnouncementsPage(
                    announcements: self.viewModel.announcements,
                    onCreate: self.createAnnouncementAction,
                    editing: self.announcementEditing,
                    onChange: { self.viewModel.apply($0) }
                )
            case let .courseware(.units(context)):
                CoursewareUnitListScreen(context: context, dependencies: self.dependencies)
            case let .courseware(.unit(context, unit)):
                CoursewareReaderScreen(context: context, unit: unit, dependencies: self.dependencies)
            }
        }
        .sheet(isPresented: self.$showingColor) {
            if case let .loaded(course, _) = self.viewModel.viewState {
                CourseColorSheet(courseTitle: course.displayTitle, selected: course.colorGroup) { group in
                    try await CourseColorService.local(courseRepository: self.dependencies.courseRepository)
                        .setColorGroup(group, courseId: course.id, orgId: course.orgId)
                    self.viewModel.applyColorGroup(group)
                }
            }
        }
        .sheet(item: self.$contactComposerVM) { vm in
            MessageComposerView(viewModel: vm, onClose: {
                self.contactComposerVM = nil
            })
        }
        .sheet(item: self.$announcementComposerVM) { vm in
            LecturerComposerView(viewModel: vm, onClose: {
                // Auto-refresh so a freshly posted announcement shows up
                // immediately, without a tab round-trip.
                if case .sentSuccess = vm.sendState {
                    Task { await self.viewModel.refresh() }
                }
                self.announcementComposerVM = nil
            })
        }
    }

    /// Launches the lecturer announcement composer for this course.
    /// Resolves the org + course title lazily so the destination
    /// stays free of the loaded-course state.
    private func startAnnouncementComposer() {
        Task {
            guard let session = try? await self.dependencies.sessionStateRepository
                .loadCurrentSession() else { return }
            let title = await (try? self.dependencies.courseRepository
                .find(id: self.courseId, orgId: session.orgId))?.displayTitle ?? self.courseId
            self.announcementComposerVM = LecturerComposerViewModel(
                mode: .announcement,
                courseId: self.courseId,
                courseTitle: title,
                orgId: session.orgId,
                repository: self.dependencies.lecturerCommunicationRepository
            )
        }
    }
}
