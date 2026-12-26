//
//  CourseCatalogueViewModel.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the "Directory" tab of the courses split.
//  Mirrors the shape of ``CoursesViewModel`` (`searchText`,
//  `availableSemesters`, `selectedSemesterId`, `selectSemester(_:)`)
//  plus the catalogue-specific `searchState`.
//
//  Live data path:
//
//    `GET /v1/courses?filter[q]=<term>&filter[fields]=title_lecturer_number&filter[semester]=<id>`
//
//  Verified against the Stud.IP 6.x source
//  (`lib/classes/JsonApi/Routes/Courses/CoursesIndex.php` –
//  `$allowedFilteringParameters` lists `q`, `fields`, `semester`, …).
//  Minimum query length is 3 characters, enforced by the server.
//
//  Self-enrolment is NOT in the JSON:API – the catalogue row's
//  "Enrol in Stud.IP" button opens the Stud.IP web course detail
//  page (`<webHome>/dispatch.php/course/details?sem_id=<courseId>`)
//  in `SFSafariViewController`, so Stud.IP's own enrolment logic
//  (capacity checks, waiting lists, course sets) stays authoritative.
//
//  Default-semester strategy: select the upcoming semester as soon as
//  it exists in Stud.IP and is visible (`semester.visible == true`);
//  fall back to the server-flagged current semester otherwise. The
//  default is **different** from the "Meine Veranstaltungen" tab,
//  which always picks the current one – the catalogue is forward-
//  looking, the enrolment list is backward-looking.
//

import Foundation
import Observation
import OSLog
import StudIpCore

@Observable
@MainActor
final class CourseCatalogueViewModel {
    // MARK: - Public state

    /// Free-text search input. Bound to the search field in
    /// ``CourseCatalogueView``. Mutating the value through the
    /// binding triggers `runSearchDebounced()` from the view's
    /// `.onChange(of:)` so the actual network call is debounced
    /// rather than per-keystroke.
    var searchText: String = ""

    /// All semesters known to the org. Populated via `bootstrap`.
    private(set) var availableSemesters: [Semester] = []

    /// Currently selected semester. `nil` until `bootstrap()` runs.
    private(set) var selectedSemesterId: String?

    /// Convenience: title of the active semester.
    var selectedSemesterTitle: String? {
        guard let id = self.selectedSemesterId else { return nil }
        return self.availableSemesters.first(where: { $0.id == id })?.title
    }

    /// Catalogue search state, driven by `runSearchDebounced`.
    private(set) var searchState: SearchState = .idle

    /// Whether the catalogue holds more matches than ``searchState`` shows.
    private(set) var hasMoreResults = false

    /// Browse-tree state – the "browse study areas" path.
    /// Visible whenever `searchText` is empty / below the
    /// 3-character threshold; the search results take over the
    /// content slot as soon as the user starts typing.
    private(set) var browseState: BrowseState = .idle

    /// Courses assigned to the current node itself while it has further
    /// nodes below it. Only a site that allows assigning courses to branches
    /// has any; they arrive after the nodes.
    private(set) var branchCourses: [CourseCatalogueResult] = []

    /// Stack of study-area nodes the user has descended into. Drives
    /// the breadcrumb / back affordance. Empty = root level.
    private(set) var browseStack: [StudyAreaNode] = []

    /// Counts browse loads. A load publishes only while its number is the
    /// latest, so a slow answer never replaces another level or semester.
    private var browseGeneration = 0

    /// Outcome of a catalogue search run.
    enum SearchState: Equatable {
        /// No query yet – view renders the marketing banner.
        case idle
        /// Query in flight.
        case searching
        /// Search returned at least one result.
        case results([CourseCatalogueResult])
        /// Search returned zero results for the given query.
        case empty(query: String)
        /// Query was rejected (server / network). The associated
        /// value is a localizable error-message key.
        case error(messageKey: String)
    }

    /// State of the browse-tree pane.
    enum BrowseState: Equatable {
        /// Initial state before the first load.
        case idle
        /// Request in flight.
        case loading
        /// Showing the children of the current node (or root nodes
        /// at depth 0).
        case nodes([StudyAreaNode])
        /// The current node has no further children – its courses
        /// for the active semester live here.
        case courses([CourseCatalogueResult])
        /// Request failed; carries a localized error-message key.
        case error(messageKey: String)
    }

    // MARK: - Dependencies

    /// Set by `bootstrap` from `CoursesRootView`. `nil` keeps the
    /// VM in preview-only mode where every search collapses to
    /// `.idle`.
    private var clientProvider: (@MainActor (String) async throws -> JsonApiClient)?
    private var orgIdProvider: (@MainActor () async -> String?)?
    private var webHomeUrlProvider: (@MainActor () async -> URL?)?

    /// Active debounce / search task. Cancelled when a new
    /// `runSearchDebounced` lands; cleared when the run finishes.
    private var searchHandle: Task<Void, Never>?

    /// Debounce window before a typed query hits the network.
    private static let debounceMilliseconds: UInt64 = 350

    /// Stud.IP-server-enforced minimum query length.
    private static let minimumQueryLength: Int = 3

    /// Most search results on screen. Stud.IPs catalogue can be huge; the
    /// view says when there are more and lets the user refine the search.
    private static let maxSearchResults = 30

    /// Page size of a node's course list, which is always loaded completely.
    private static let coursesPerPage = 100

    /// `nonisolated` so closures captured by detached / TaskGroup
    /// workers (e.g. the parallel courseinfo lookup in `prune`) can
    /// log without bouncing back to the main actor first.
    private nonisolated static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses.catalogue"
    )

    // MARK: - Init

    init() {}

    // MARK: - Bootstrap

    /// Hooks the VM into the live semester list + the live API
    /// client provider. Picks the upcoming semester when one
    /// exists; falls back to the server-current one. A semester already
    /// selected stays while the list has it: the tab calls this each time
    /// it appears. The catalogue
    /// search uses the same `clientProvider` the rest of the app
    /// uses, so authorisation + token refresh are free.
    func bootstrap(
        semesters: [Semester],
        now: Date = Date(),
        clientProvider: (@MainActor (String) async throws -> JsonApiClient)? = nil,
        orgIdProvider: (@MainActor () async -> String?)? = nil,
        webHomeUrlProvider: (@MainActor () async -> URL?)? = nil
    ) {
        let providersWereNil = (self.clientProvider == nil || self.orgIdProvider == nil)
        self.availableSemesters = semesters.sorted(by: Semester.chronological)
        if self.selectedSemesterTitle == nil {
            self.selectedSemesterId = Self.defaultSemester(in: self.availableSemesters, now: now)?.id
        }
        if let clientProvider {
            self.clientProvider = clientProvider
        }
        if let orgIdProvider {
            self.orgIdProvider = orgIdProvider
        }
        if let webHomeUrlProvider {
            self.webHomeUrlProvider = webHomeUrlProvider
        }
        // Race guard: the user can tap the Verzeichnis tab BEFORE
        // `CoursesViewModel.loadCourses()` has fetched the semester
        // list and the host has wired the providers. In that case
        // `loadBrowseLevel()` returns early, and on its own the view
        // would keep spinning forever. So we record that the user
        // wanted to load (via `pendingAutoLoad`) and re-trigger as soon
        // as bootstrap actually delivers the providers.
        if providersWereNil,
           self.clientProvider != nil,
           self.orgIdProvider != nil,
           self.pendingAutoLoad {
            self.pendingAutoLoad = false
            BootTimeline.shared.event(
                BootPhase.featCatalogueBrowse,
                info: "bootstrap=late retry-pending-load"
            )
            Task { await self.loadBrowseLevel() }
        }
    }

    /// Set when `loadBrowseLevel()` is called before `bootstrap()` has
    /// completed (providers still nil). Cleared on the first
    /// `bootstrap()` that finishes the wiring. Without this latch the
    /// view would have to be re-opened by the user after the racy
    /// initial load.
    private var pendingAutoLoad: Bool = false

    /// User-driven semester change from the picker. Re-runs the
    /// search immediately and resets the browse pane to its root
    /// so the visible results match the freshly-selected semester
    /// scope. The browse pop is intentional: a node 3 levels deep
    /// might be pruned away entirely under the new semester – the
    /// user's mental anchor changes with the filter, so popping
    /// back to root is less surprising than landing in an empty
    /// state half-way down a tree.
    func selectSemester(_ id: String) async {
        guard self.availableSemesters.contains(where: { $0.id == id }) else { return }
        self.selectedSemesterId = id
        // A browse load for the previous semester ends here, not only once
        // the search below is through.
        self.browseGeneration += 1
        self.browseStack.removeAll()
        self.browseState = .loading
        if self.canSearch(text: self.searchText) {
            await self.runSearchImmediate(query: self.searchText)
        }
        await self.loadBrowseLevel()
    }

    // MARK: - Search

    /// Entry point from the view's `.onChange(of: searchText)`.
    /// Cancels any running debounce/search task, starts a new one
    /// that sleeps the debounce window and then runs the actual
    /// search. Empty / too-short queries collapse to `.idle`.
    func runSearchDebounced() {
        self.searchHandle?.cancel()
        let snapshot = self.searchText
        guard self.canSearch(text: snapshot) else {
            self.searchState = .idle
            return
        }
        self.searchState = .searching
        self.searchHandle = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.debounceMilliseconds * 1_000_000)
            } catch {
                return // cancelled during debounce
            }
            guard Task.isCancelled == false else { return }
            await self?.runSearchImmediate(query: snapshot)
        }
    }

    /// Fires the actual JSON:API call. Public so the test target
    /// can drive the search path without going through the
    /// debounce timer.
    func runSearchImmediate(query: String) async {
        guard self.canSearch(text: query), let clientProvider, let orgIdProvider else {
            self.searchState = .idle
            return
        }
        let semesterId = self.selectedSemesterId
        guard let orgId = await orgIdProvider() else {
            self.publishSearch(.idle, query: query, semesterId: semesterId)
            return
        }

        let client: JsonApiClient
        do {
            client = try await clientProvider(orgId)
        } catch {
            Self.logger
                .error(
                    "catalogue: client provider failed: \(String(describing: error), privacy: .private(mask: .hash))"
                )
            self.publishSearch(
                .error(messageKey: "feat.courses.catalogue.search.error.network"),
                query: query, semesterId: semesterId
            )
            return
        }

        var filters: [String: String] = [
            "q": query,
            "fields": "title_lecturer_number"
        ]
        if let semesterId {
            filters["semester"] = semesterId
        }

        let webHome = await self.webHomeUrlProvider?()
        let resources: [CourseResource]
        do {
            resources = try await client.collectPages(
                CourseResource.self,
                at: "courses",
                filters: filters,
                // One more than shown tells whether there are more.
                pageSize: Self.maxSearchResults + 1,
                limit: Self.maxSearchResults + 1
            )
        } catch {
            Self.logger.error("catalogue: search failed: \(String(describing: error), privacy: .private(mask: .hash))")
            self.publishSearch(
                .error(messageKey: "feat.courses.catalogue.search.error.network"),
                query: query, semesterId: semesterId
            )
            return
        }

        let collected = resources.prefix(Self.maxSearchResults)
            .map { CourseCatalogueResult(resource: $0, webHomeUrl: webHome) }
        self.publishSearch(
            collected.isEmpty ? .empty(query: query) : .results(collected),
            query: query, semesterId: semesterId,
            hasMore: resources.count > collected.count
        )
    }

    /// Shows the outcome of a search unless the screen asks for another by now.
    private func publishSearch(_ state: SearchState, query: String, semesterId: String?, hasMore: Bool = false) {
        guard self.isCurrentSearch(query: query, semesterId: semesterId) else { return }
        self.searchState = state
        self.hasMoreResults = hasMore
    }

    /// Whether the screen still asks for this search. A newer text or semester
    /// runs its own, and a cleared field shows no results at all.
    private func isCurrentSearch(query: String, semesterId: String?) -> Bool {
        Task.isCancelled == false && query == self.searchText && semesterId == self.selectedSemesterId
    }

    private func canSearch(text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).count >= Self.minimumQueryLength
    }

    // MARK: - Browse-tree

    /// Active "deepest" node – the one whose children (or courses)
    /// the view currently renders. `nil` while at root level.
    var currentBrowseNode: StudyAreaNode? {
        self.browseStack.last
    }

    /// Loads the children of the deepest stacked node, or the root
    /// level when `browseStack` is empty. Fires automatically when
    /// the view appears and the browse pane is still on `.idle`.
    func loadBrowseLevel() async {
        self.browseGeneration += 1
        let generation = self.browseGeneration
        // Guard breakdown for trace clarity: each missing piece gets
        // its own event so the next trace tells us exactly which
        // dependency hadn't arrived when the user tapped the tab.
        guard let clientProvider else {
            self.waitForDependencies(reason: "no_client_provider")
            return
        }
        guard let orgIdProvider else {
            self.waitForDependencies(reason: "no_org_id_provider")
            return
        }
        let resolvedOrgId = await orgIdProvider()
        guard generation == self.browseGeneration else { return }
        guard let orgId = resolvedOrgId else {
            self.waitForDependencies(reason: "org_id_provider_returned_nil")
            return
        }
        self.pendingAutoLoad = false
        self.browseState = .loading
        self.branchCourses = []
        let client: JsonApiClient
        do {
            client = try await clientProvider(orgId)
        } catch {
            Self.logger
                .error("browse: client provider failed: \(String(describing: error), privacy: .private(mask: .hash))")
            self.publishBrowse(
                .error(messageKey: "feat.courses.catalogue.browse.error.network"),
                generation: generation
            )
            return
        }
        guard generation == self.browseGeneration else { return }

        await self.loadCurrentLevel(client: client, generation: generation)
    }

    /// Remembers that the first load has to run once its dependencies are there.
    private func waitForDependencies(reason: String) {
        self.pendingAutoLoad = true
        BootTimeline.shared.event(
            BootPhase.featCatalogueBrowse,
            info: "early-return reason=\(reason) – latched pending"
        )
        self.browseState = .loading
    }

    /// Loads the children of the current node, or its courses at a leaf.
    private func loadCurrentLevel(client: JsonApiClient, generation: Int) async {
        // Stud.IP-6.x routing.
        //
        // For *children* (inner nodes) we stick with `/study-areas/…`:
        // the top-level entry point is `study-areas/root/children`
        // (the synthetic root has the literal id `root`), and
        // drill-downs use `study-areas/<rawId>/children`. The raw
        // id sits in `attributes.id` on the wire; the resource
        // decoder already merges it over the prefixed top-level id.
        //
        // For *courses* (leaves) we deliberately switch to
        // `/tree-node/<prefixed-id>/courses`. The `/study-areas/<id>/courses`
        // route triggers an upstream Stud.IP SQL bug for users
        // with `SEM_VISIBILITY_PERM` when no semester filter is
        // passed – `getCoursesCondition` builds an empty
        // `WHERE  AND …` clause and the server returns 500. The
        // tree-node-rooted route uses the same data but a
        // different code path that doesn't trip the bug, and it
        // accepts `filter[semester]` (the study-areas variant
        // rejects it as "not allowed").
        if let current = self.currentBrowseNode, current.hasChildren == false {
            await self.loadCoursesForCurrentLeaf(
                client: client,
                treeNodeId: current.treeNodeId,
                generation: generation
            )
        } else {
            let path = if let current = self.currentBrowseNode {
                "study-areas/\(current.id)/children"
            } else {
                "study-areas/root/children"
            }
            await self.loadNodes(client: client, path: path, generation: generation)
        }
    }

    /// Shows the outcome of browse load `generation` unless a newer load has
    /// started. A cancelled load has no usable outcome – its collection may
    /// have ended early – so the pane returns to `.idle` and loads again on
    /// the next appearance. Returns whether `state` is on screen.
    @discardableResult
    private func publishBrowse(_ state: BrowseState, generation: Int) -> Bool {
        guard generation == self.browseGeneration else { return false }
        guard Task.isCancelled == false else {
            self.browseState = .idle
            return false
        }
        self.browseState = state
        return true
    }

    /// Drill down one level. Pushes `node` onto the stack and
    /// fetches its children (or courses on a leaf).
    func openBrowseNode(_ node: StudyAreaNode) async {
        self.browseStack.append(node)
        await self.loadBrowseLevel()
    }

    /// Pop one level. Used by the back affordance.
    func popBrowseNode() async {
        guard self.browseStack.isEmpty == false else { return }
        self.browseStack.removeLast()
        await self.loadBrowseLevel()
    }

    private func loadNodes(client: JsonApiClient, path: String, generation: Int) async {
        let timelineToken = BootTimeline.shared.beginInterval(
            BootPhase.featCatalogueBrowse,
            info: "depth=\(self.browseStack.count)"
        )
        defer { BootTimeline.shared.endInterval(timelineToken) }

        let resources: [StudyAreaResource]
        do {
            resources = try await client.collectPages(StudyAreaResource.self, at: path, allowsPartial: true)
        } catch {
            BootTimeline.shared.event(
                BootPhase.featCatalogueBrowse,
                info: "children=failed"
            )
            Self.logger
                .error(
                    "browse: load nodes failed: path=\(path, privacy: .private(mask: .hash)) error=\(String(describing: error), privacy: .private(mask: .hash))"
                )
            self.publishBrowse(
                .error(messageKey: "feat.courses.catalogue.browse.error.network"),
                generation: generation
            )
            return
        }
        let candidates = resources
            .filter(\.visible)
            .map(StudyAreaNode.init(resource:))
            .sorted(by: StudyAreaNode.displayOrder)
        BootTimeline.shared.event(
            BootPhase.featCatalogueBrowse,
            info: "children=\(candidates.count) – rendering candidates"
        )

        // Show candidates immediately. Without this the user stares at
        // a spinner for the whole `prune` round – with N
        // candidates at root and the prune cap of 6, the per-node
        // `courseinfo` probes can take 10+ s before the first paint.
        // The prune step is a politeness optimisation ("hide branches
        // that lead nowhere"), not a correctness gate, so it can run
        // in the background.
        guard self.publishBrowse(.nodes(candidates), generation: generation) else { return }
        await self.loadBranchCourses(client: client, generation: generation)

        // Background prune.
        let pruneStart = ContinuousClock().now
        let pruned = await self.prune(candidates: candidates, client: client)
        let pruneDur = Duration.seconds(0) + (ContinuousClock().now - pruneStart)
        let dropped = candidates.count - pruned.count
        BootTimeline.shared.event(
            BootPhase.featCatalogueBrowse,
            info: "prune=done kept=\(pruned.count) dropped=\(dropped) dur=\(pruneDur)"
        )

        // Only apply the prune result while this level is on screen; the
        // unpruned list stays when the load was cancelled meanwhile.
        guard generation == self.browseGeneration, Task.isCancelled == false else {
            BootTimeline.shared.event(
                BootPhase.featCatalogueBrowse,
                info: "prune=skipped (user moved on)"
            )
            return
        }
        if pruned.count != candidates.count {
            self.browseState = .nodes(pruned)
        }
    }

    /// Max in-flight courseinfo requests during prune. Stud.IP's
    /// default keepalive accepts a few parallel requests; 6 mirrors
    /// the aggregation concurrency used by the sync services and
    /// keeps the catalogue load gentle on busy institution servers.
    private static let pruneConcurrency = 6

    /// Filters out subtrees that contain zero courses for the
    /// active semester. Calls `GET /tree-node/<id>/courseinfo`
    /// in parallel for every candidate – the route is cheap
    /// (`countCourses` server-side) and lets the user avoid
    /// drilling into branches that lead nowhere.
    ///
    /// Per-node failures are silent: if the courseinfo call
    /// errors out (server hiccup, transport flake), we keep the
    /// node visible. That's the safer default – a missing
    /// courseinfo lookup must never make a real branch disappear.
    private func prune(
        candidates: [StudyAreaNode],
        client: JsonApiClient
    ) async -> [StudyAreaNode] {
        if candidates.isEmpty { return candidates }
        let semesterId = self.selectedSemesterId
        let counts = await withTaskGroup(of: (String, Int?).self) { group in
            var pending = candidates.makeIterator()
            for _ in 0 ..< min(Self.pruneConcurrency, candidates.count) {
                Self.enqueueCourseCount(for: pending.next(), semesterId: semesterId, client: client, into: &group)
            }
            var counts: [String: Int?] = [:]
            while let (id, count) = await group.next() {
                counts[id] = count
                // Top up so `pruneConcurrency` requests stay in flight
                // until the candidate list is exhausted.
                Self.enqueueCourseCount(for: pending.next(), semesterId: semesterId, client: client, into: &group)
            }
            return counts
        }
        return Self.droppingEmptyBranches(candidates, counts: counts)
    }

    /// Adds one courseinfo lookup for `node` to `group`; no-op for `nil`.
    private nonisolated static func enqueueCourseCount(
        for node: StudyAreaNode?,
        semesterId: String?,
        client: JsonApiClient,
        into group: inout TaskGroup<(String, Int?)>
    ) {
        guard let node else { return }
        let nodeId = node.id
        let treeNodeId = node.treeNodeId
        group.addTask {
            do {
                let count = try await client.fetchTreeNodeCourseCount(treeNodeId: treeNodeId, semesterId: semesterId)
                return (nodeId, count)
            } catch {
                let reason = String(describing: error)
                Self.logger.info(
                    "browse: courseinfo failed for \(treeNodeId, privacy: .private(mask: .hash)): \(reason, privacy: .private(mask: .hash))"
                )
                return (nodeId, nil)
            }
        }
    }

    /// Keeps nodes with a positive or unknown course count; hides confirmed zeros.
    nonisolated static func droppingEmptyBranches(
        _ candidates: [StudyAreaNode],
        counts: [String: Int?]
    ) -> [StudyAreaNode] {
        candidates.filter { node in
            guard let count = counts[node.id].flatMap({ $0 }) else { return true }
            return count > 0
        }
    }

    /// All courses assigned to `treeNodeId` itself in the active semester.
    private func courses(of treeNodeId: String, client: JsonApiClient) async throws -> [CourseCatalogueResult] {
        let webHome = await self.webHomeUrlProvider?()
        var filters: [String: String] = [:]
        if let semesterId = self.selectedSemesterId {
            filters["semester"] = semesterId
        }
        return try await client.collectPages(
            CourseResource.self,
            at: "tree-node/\(treeNodeId)/courses",
            filters: filters,
            pageSize: Self.coursesPerPage,
            allowsPartial: true
        )
        .map { CourseCatalogueResult(resource: $0, webHomeUrl: webHome) }
    }

    /// Best effort: the nodes stay usable without the courses beside them.
    private func loadBranchCourses(client: JsonApiClient, generation: Int) async {
        guard let node = self.currentBrowseNode,
              let courses = try? await self.courses(of: node.treeNodeId, client: client),
              generation == self.browseGeneration
        else { return }
        self.branchCourses = courses
    }

    private func loadCoursesForCurrentLeaf(
        client: JsonApiClient,
        treeNodeId: String,
        generation: Int
    ) async {
        do {
            let results = try await self.courses(of: treeNodeId, client: client)
            self.publishBrowse(.courses(results), generation: generation)
        } catch {
            Self.logger
                .error(
                    """
                    browse: load courses failed: node=\(treeNodeId, privacy: .private(mask: .hash)) \
                    error=\(String(describing: error), privacy: .private(mask: .hash))
                    """
                )
            self.publishBrowse(
                .error(messageKey: "feat.courses.catalogue.browse.error.network"),
                generation: generation
            )
        }
    }

    // MARK: - Default-semester resolution

    /// Picks the "best default" semester for the catalogue. Order:
    ///   1. The closest upcoming visible semester (`start > now`,
    ///      sorted by `start` ascending → take the earliest).
    ///   2. The server-flagged current semester.
    ///   3. The latest known visible semester (fallback for empty/
    ///      misconfigured semester lists).
    static func defaultSemester(in semesters: [Semester], now: Date) -> Semester? {
        SemesterSelector.defaultSemester(in: semesters, now: now)
    }
}

// MARK: - Browse value type

/// Display-ready study-area node. Stripped down from the wire
/// resource so the view layer doesn't see kebab-case attribute
/// names. Stud.IP 6.x's `TreeNode` schema exposes no `priority`
/// or `type-name`, so the node sorts alphabetically and the row
/// shows no per-node-type subtitle.
struct StudyAreaNode: Equatable, Identifiable {
    let id: String
    let name: String
    let hasChildren: Bool

    init(resource: StudyAreaResource) {
        self.id = resource.id
        self.name = resource.name
        self.hasChildren = resource.hasChildren
    }

    /// Namespaced JSON:API id Stud.IP uses on the `/tree-node/<id>/…`
    /// routes (`courseinfo`, `children`, `courses`). The catalogue
    /// only ever browses real study areas, so the classname prefix
    /// is hard-coded; an MVV browse in a later release would carry
    /// its own classname through here.
    nonisolated var treeNodeId: String {
        "StudipStudyArea_\(self.id)"
    }

    /// Alphabetic, case-insensitive. The server sometimes returns
    /// areas in insertion order, which is meaningless to the user.
    static func displayOrder(_ lhs: StudyAreaNode, _ rhs: StudyAreaNode) -> Bool {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}

// MARK: - Result value type

/// Display-ready catalogue result. Lives in this VM so the result
/// list doesn't depend on the full `Course` domain type. Carries
/// the deep-link URL for the Stud.IP-Web enrolment so the row's
/// "Anmelden"-Button can open it directly.
struct CourseCatalogueResult: Equatable, Identifiable {
    let id: String
    let displayTitle: String
    let subtitle: String?
    let courseNumber: String?
    /// Stud.IP-Web URL of the course detail page. `nil` when the
    /// org snapshot doesn't carry a `webHomeUrl` – the row then
    /// hides the enrolment button instead of pointing at nothing.
    let webDetailUrl: URL?

    init(resource: CourseResource, webHomeUrl: URL?) {
        self.id = resource.id
        self.displayTitle = EventTitleCleaner.clean(resource.title)
        self.subtitle = resource.subtitle?.isNotEmpty == true ? resource.subtitle : nil
        self.courseNumber = resource.courseNumber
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
