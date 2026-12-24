//
//  EventsRootView.swift
//  App / Features / Events
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Feature root for the schedule tab.
//
//  `NavigationStack` with `.navigationDestination(item:)` for exactly
//  one push path: list → ``EventDetailView``. When the user taps the
//  title of a course in the detail view, we propagate the course ID
//  to the caller (``MainTabView``), which coordinates the tab switch
//  to the courses tab + push of ``CourseDetailView``. The
//  EventsRootView itself does **not** push into the courses tab –
//  that would be a cross-tab move in the wrong stack.
//
//  Pull-to-refresh via `.refreshable`.
//
//  A segmented control "list ↔ timetable" lives at the top of the
//  view. The timetable variant is plugged in by the tab shell via
//  ``ScheduleWeekEmbedding``.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Display modes of the schedule tab.
enum TermineViewMode: Hashable {
    case list
    case week
}

struct EventsRootView: View {
    @Bindable var viewModel: EventsViewModel

    /// Timetable. `nil` = the tab wrapper has not yet performed the lazy
    /// init; the UI renders a neutral background until then.
    var scheduleWeek: ScheduleWeekEmbedding?

    /// "Subscribe personal calendar" flow.
    var calendarSubscribe: CalendarSubscribeEmbedding?

    /// Active org ID for the subscribe-VM bind. The subscribe button
    /// lives in the list view, so we need the org ID on the
    /// `EventsRootView` level directly – otherwise the subscribe flow
    /// would not work before the timetable tab was first opened.
    /// `nil` until the bootstrap `loadAvatarInitials()` has run.
    var currentOrgId: String?

    /// Invoked when the user taps the title of a course in the
    /// ``EventDetailView``. The caller (``MainTabView``) then
    /// switches to the courses tab and pushes the course detail view.
    /// A session to open as soon as the stack is up (from the overview);
    /// consumed on use.
    @Binding var pendingEvent: Event?

    let onSelectCourseFromEvent: (String) -> Void

    /// Counter from the Termine-tab header menu – fires the
    /// subscribe-sheet for the personal calendar feed.
    var subscribeTrigger: Int = 0
    /// Counter from the Termine-tab header menu – switches to the
    /// timetable and opens its PDF share sheet.
    var savePDFTrigger: Int = 0
    /// Counter from the Termine-tab header menu – switches to the
    /// timetable and opens its print dialog.
    var printTrigger: Int = 0
    /// Counter from the Termine-tab header menu – scrolls the list to today.
    var jumpTodayTrigger: Int = 0
    /// Shared with the header menu's "show past events" entry, so the entry
    /// and the row at the bottom of the list stay in step.
    var showPastBinding: Binding<Bool>?
    /// Counter from the Termine-tab header menu – exports the listed events
    /// as a calendar file.
    var exportTrigger: Int = 0

    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedEvent: Event?

    /// Active display mode (list vs. timetable). Default: `.list`.
    @State private var viewMode: TermineViewMode = .list

    /// Save or print waiting for the timetable to load.
    @State private var pendingScheduleOutput: ScheduleOutput?

    /// Sheet state for the "subscribe personal calendar" flow. The
    /// button lives in the calendar/list view because it semantically
    /// fits the list (events calendar, not timetable).
    @State private var showSubscribeSheet = false

    /// Non-nil while the calendar-export share sheet is up.
    @State private var calendarExportItem: SchedulePDFShareItem?

    /// The list shows no events, so there is nothing to export.
    @State private var showNothingToExport = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                self.viewModePicker
                Divider()
                self.content
            }
            .task(id: self.pendingEvent?.id) {
                guard let event = self.pendingEvent else { return }
                self.pendingEvent = nil
                self.selectedEvent = event
            }
            .navigationDestination(item: self.$selectedEvent) { event in
                EventDetailView(
                    event: event,
                    onSelectCourse: { courseId in
                        self.onSelectCourseFromEvent(courseId)
                    }
                )
            }
            .studAppMainNavBar(title: "tab.schedule.title")
        }
        .task { await self.viewModel.load() }
        // App returns from background (or short-term inactive, e.g.
        // control center) → re-sync events. iOS 17 `.onChange` does not
        // fire on initial value, so no double sync with `.task`.
        .onChange(of: self.scenePhase) { oldPhase, newPhase in
            guard newPhase == .active, oldPhase != .active else { return }
            Task { await self.viewModel.load() }
            if self.viewMode == .week {
                Task { await self.scheduleWeek?.refresh() }
            }
        }
        // When switching to the timetable: load if not already loaded.
        .onChange(of: self.viewMode) { _, newMode in
            guard newMode == .week else {
                self.pendingScheduleOutput = nil
                return
            }
            Task { await self.scheduleWeek?.refresh() }
        }
        // Header-menu trigger: "Kalender abonnieren". The dispatch
        // logic (VM bind + sheet open) is driven by the menu's
        // monotonic counter.
        .onChange(of: self.subscribeTrigger) { _, _ in
            self.triggerSubscribeSheet()
        }
        // Header-menu triggers: only the timetable can be saved and printed,
        // so both switch to it first.
        .onChange(of: self.savePDFTrigger) { _, _ in
            self.viewMode = .week
            self.pendingScheduleOutput = .savePDF
        }
        .onChange(of: self.printTrigger) { _, _ in
            self.viewMode = .week
            self.pendingScheduleOutput = .print
        }
        // Header-menu trigger: a one-off calendar file of the listed events.
        // The subscription above is the live path; this is the snapshot, for
        // anyone who wants the dates in their own calendar without a feed.
        .onChange(of: self.exportTrigger) { _, _ in
            self.exportEventsAsCalendar()
        }
        .sheet(item: self.$calendarExportItem) { item in
            FileShareSheet(url: item.url, subject: item.subject)
        }
        .alert("feat.events.empty.title", isPresented: self.$showNothingToExport) {
            Button("common.ok", role: .cancel) {}
        }
        // Subscribe sheet from the list view (see `content` `.list`
        // path). Lives at the NavigationStack level so the VM bind
        // runs cleanly regardless of the tab-switch path.
        .sheet(isPresented: self.$showSubscribeSheet) {
            if let calendarSubscribe {
                calendarSubscribe.makeSheet { self.showSubscribeSheet = false }
            }
        }
    }

    // MARK: - View mode picker

    private var viewModePicker: some View {
        Picker(selection: self.$viewMode) {
            Text("feat.schedule.viewmode.list.title")
                .tag(TermineViewMode.list)
                .accessibilityLabel(Text("feat.schedule.viewmode.list.a11y_label"))
            Text("feat.schedule.viewmode.week.title")
                .tag(TermineViewMode.week)
                .accessibilityLabel(Text("feat.schedule.viewmode.week.a11y_label"))
        } label: {
            Text("feat.schedule.viewmode.list.a11y_label")
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
    }

    // MARK: - Content (list vs. timetable)

    @ViewBuilder
    private var content: some View {
        switch self.viewMode {
        case .list:
            // The header menu carries the "Kalender abonnieren" entry
            // alongside PDF / print so the action surface stays in one
            // predictable place. The sheet-open logic lives in the
            // `.onChange(of: subscribeTrigger)` hook above.
            EventsView(
                state: self.viewModel.viewState,
                onSelect: { event in
                    self.selectedEvent = event
                },
                onRetry: {
                    await self.viewModel.load()
                },
                jumpTodayTrigger: self.jumpTodayTrigger,
                showPastBinding: self.showPastBinding
            )
        case .week:
            if let scheduleWeek {
                // ScheduleScene renders the weekly timetable of the
                // semester picked above it; dated appointments stay in
                // the list mode.
                //
                // A tap on a slot block is forwarded as a course ID;
                // we resolve it to the nearest Event in the loaded
                // events list and push the same EventDetailView the
                // list view uses, so the tap behaviour matches across
                // both schedule modes.
                scheduleWeek.makeScene(
                    { courseId in self.handleScheduleSlotTap(courseId: courseId) },
                    self.$pendingScheduleOutput
                )
            } else {
                Color(UIColor.systemBackground).ignoresSafeArea()
            }
        }
    }

    /// Resolves a tap on a course-bound schedule slot to the same
    /// detail screen the list view shows.
    ///
    /// Strategy:
    ///   1. Find the next upcoming Event for `courseId` (start ≥ now).
    ///   2. If none, fall back to the most recent past Event.
    ///   3. If the events list has no occurrence at all (e.g. the
    ///      list tab was never opened so events aren't loaded yet),
    ///      cross-tab into the courses tab and push the course detail
    ///      there – better than swallowing the tap.
    private func handleScheduleSlotTap(courseId: String) {
        if case let .loaded(events) = self.viewModel.viewState {
            let courseEvents = events.filter { $0.courseId == courseId }
            let now = Date()
            let upcoming = courseEvents
                .filter { $0.start >= now }
                .min(by: { $0.start < $1.start })
            let mostRecent = courseEvents.max(by: { $0.start < $1.start })
            if let target = upcoming ?? mostRecent {
                self.selectedEvent = target
                return
            }
        }
        // No matching event in the loaded list – bounce to the
        // courses tab so the user still ends up at the right course.
        self.onSelectCourseFromEvent(courseId)
    }

    // MARK: - Calendar subscribe

    /// Writes the listed events to a calendar file and offers it for sharing.
    ///
    /// Exports what the list shows rather than everything cached: the user
    /// picked a semester, and handing them dates they did not ask for would be
    /// a surprise in their calendar, which is the worst place for one.
    private func exportEventsAsCalendar() {
        guard case let .loaded(loaded) = self.viewModel.viewState else { return }
        let events = EventsView.exportedEvents(loaded, showPast: self.showPastBinding?.wrappedValue ?? false)
        guard events.isEmpty == false else {
            self.showNothingToExport = true
            return
        }
        let ics = ICalendarDocument.build(events: events) { code in
            String(localized: "feat.events.export.course_number \(code)")
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("studapp-termine.ics", isDirectory: false)
        do {
            try Data(ics.utf8).write(to: url, options: [.atomic])
            self.calendarExportItem = SchedulePDFShareItem(
                url: url,
                subject: String(localized: "feat.events.export.subject")
            )
        } catch {
            // Temporary storage is writable in every situation the app runs in;
            // a failure here has no action the user could take.
        }
    }

    /// Binds the subscribe view model to the active org and opens the sheet.
    /// The bind call is idempotent: it reloads the keychain state if the
    /// user deleted the key since the last open.
    private func triggerSubscribeSheet() {
        guard let calendarSubscribe,
              let orgId = currentOrgId
        else {
            return
        }
        Task { @MainActor in
            await calendarSubscribe.bind(orgId)
            self.showSubscribeSheet = true
        }
    }
}

// MARK: - Previews

#if DEBUG

    #Preview("Loaded") {
        let vm = EventsViewModel(initialState: .loaded(Event.previewSet))
        EventsRootView(viewModel: vm, pendingEvent: .constant(nil), onSelectCourseFromEvent: { _ in })
    }

    #Preview("Loading") {
        let vm = EventsViewModel(initialState: .loading)
        EventsRootView(viewModel: vm, pendingEvent: .constant(nil), onSelectCourseFromEvent: { _ in })
    }

    #Preview("Error") {
        let vm = EventsViewModel(initialState: .error("feat.events.error.network"))
        EventsRootView(viewModel: vm, pendingEvent: .constant(nil), onSelectCourseFromEvent: { _ in })
    }

#endif
