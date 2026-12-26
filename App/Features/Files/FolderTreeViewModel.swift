//
//  FolderTreeViewModel.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for a folder list view.
//
//  Load path (cache-then-sync, analogous to ``CoursesViewModel``):
//    1. Active org from ``SessionStateRepository``
//    2. Cache: subfolders + FileRefs from the respective repos
//    3. API sync depending on the source:
//       - `.courseRoot(courseId)` → `GET /courses/{id}/folders`
//         (= subfolders). No FileRefs on the course-root level (Stud.IP
//         by default does NOT place them directly in the course root
//         but in its subfolders – default pattern "Allgemein",
//         "Material", etc.).
//       - `.subfolder(folderId)` → `GET /folders/{id}/folders`
//         + `GET /folders/{id}/file-refs`
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// Source of the folder data – determines which API routes we call
/// and which cache filters we apply.
enum FolderSource: Hashable {
    case courseRoot(courseId: String)
    case subfolder(folderId: String)
    /// Personal user root (Stud.IP `users/{id}/folders`). Behaves
    /// structurally like `courseRoot` – top-level folders are
    /// listed, FileRefs only appear on drill-down.
    case userRoot(userId: String)
}

/// State of the folder tree view.
enum FolderTreeViewState: Equatable {
    case loading
    case loaded(folders: [Folder], fileRefs: [FileRef])
    case error(String)
}

/// View model for ``FolderTreeView``.
@Observable
@MainActor
final class FolderTreeViewModel {
    var viewState: FolderTreeViewState = .loading

    let source: FolderSource

    /// Current folder for `.subfolder` source – pulled once from the
    /// `FolderRepository` in the load path so the UI can react to
    /// server authority flags (in particular `Folder/isWritable`
    /// for the upload FAB). `nil` for course / user-root source
    /// (there is no single folder reference there).
    private(set) var currentFolder: Folder?

    /// The tab's uploads. `nil` makes the folder browse-only.
    let uploads: FolderUploads?

    /// Whether uploading is offered: only where the server allows writing
    /// and this screen can upload at all.
    var canUpload: Bool {
        self.uploads != nil && self.currentFolder?.isWritable == true
    }

    private let folderRepository: (any FolderRepository)?
    private let fileRefRepository: (any FileRefRepository)?
    private let factory: JsonApiClientFactory?
    private let sessionRepository: (any SessionStateRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.files.tree"
    )

    /// Production init.
    init(
        source: FolderSource,
        folderRepository: any FolderRepository,
        fileRefRepository: any FileRefRepository,
        jsonApiClientFactory: JsonApiClientFactory,
        sessionStateRepository: any SessionStateRepository,
        uploads: FolderUploads? = nil
    ) {
        self.source = source
        self.folderRepository = folderRepository
        self.fileRefRepository = fileRefRepository
        self.factory = jsonApiClientFactory
        self.sessionRepository = sessionStateRepository
        self.uploads = uploads
    }

    /// Preview init. Optional `currentFolder` and uploads for tests of
    /// what the folder offers.
    init(
        source: FolderSource,
        initialState: FolderTreeViewState,
        currentFolder: Folder? = nil,
        uploads: FolderUploads? = nil
    ) {
        self.source = source
        self.viewState = initialState
        self.currentFolder = currentFolder
        self.folderRepository = nil
        self.fileRefRepository = nil
        self.factory = nil
        self.sessionRepository = nil
        self.uploads = uploads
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
        if self.activeLoadTask == task { self.activeLoadTask = nil }
    }

    /// Loads with a request sent after this call. ``load()`` alone would
    /// join a running load, whose answer may predate the caller's change.
    func loadAfterRunningLoad() async {
        if let running = self.activeLoadTask {
            await running.value
            if self.activeLoadTask == running { self.activeLoadTask = nil }
        }
        await self.load()
    }

    private func performLoad() async {
        // Tag the trace with the source so a hanging "Verzeichnis" view
        // can be distinguished from a subfolder drill-down or the
        // personal-root view at a glance. `featFolderTreeLoad` is a
        // distinct phase from the background `sync.fileref` storm so
        // the trace shows the foreground tap directly.
        let sourceTag = self.timelineSourceTag()
        let timelineToken = BootTimeline.shared.beginInterval(
            BootPhase.featFolderTreeLoad,
            info: sourceTag
        )
        defer { BootTimeline.shared.endInterval(timelineToken) }

        guard
            let folderRepository,
            let fileRefRepository,
            let factory,
            let sessionRepository
        else {
            BootTimeline.shared.event(
                BootPhase.featFolderTreeLoad,
                info: "\(sourceTag) preview-or-unconfigured"
            )
            return
        }

        let epoch = SessionEpoch.shared.current
        guard let orgId = await resolveOrgId(
            sessionRepository: sessionRepository, sourceTag: sourceTag
        ) else { return }

        // For a subfolder source, pull the folder record once from the
        // cache so the upload FAB knows the `isWritable` flag.
        // Best-effort – a missing cache hit does not block the sync.
        if case let .subfolder(folderId) = source {
            self.currentFolder = try? await folderRepository.find(id: folderId, orgId: orgId)
        }

        // Cache first.
        let cached = try? await loadFromCache(
            orgId: orgId,
            folderRepository: folderRepository,
            fileRefRepository: fileRefRepository
        )
        let cacheHit = (cached?.folders.isEmpty == false || cached?.fileRefs.isEmpty == false)
        BootTimeline.shared.event(
            BootPhase.featFolderTreeLoad,
            info: "\(sourceTag) cache=\(cacheHit ? "hit folders=\(cached?.folders.count ?? 0) fileRefs=\(cached?.fileRefs.count ?? 0)" : "miss")"
        )
        if let cached, cacheHit {
            self.viewState = .loaded(folders: cached.folders, fileRefs: cached.fileRefs)
        }

        await self.syncAndApply(
            orgId: orgId, factory: factory,
            folderRepository: folderRepository, fileRefRepository: fileRefRepository,
            sourceTag: sourceTag, epoch: epoch
        )
    }

    /// Resolves the active org id, setting an error view state (and tracing the
    /// reason) when there is no session or the session load fails.
    private func resolveOrgId(
        sessionRepository: any SessionStateRepository,
        sourceTag: String
    ) async -> String? {
        do {
            guard let session = try await sessionRepository.loadCurrentSession() else {
                BootTimeline.shared.event(
                    BootPhase.featFolderTreeLoad,
                    info: "\(sourceTag) error=no_session"
                )
                self.viewState = .error("feat.files.error.no_session")
                return nil
            }
            return session.orgId
        } catch {
            BootTimeline.shared.event(
                BootPhase.featFolderTreeLoad,
                info: "\(sourceTag) error=session_load_failed"
            )
            self.viewState = .error("feat.files.error.network")
            return nil
        }
    }

    /// Runs the network sync and applies its result to the view state. A cached
    /// view stays put on cancellation/failure so a transient error never blanks
    /// already-shown content.
    private func syncAndApply(
        orgId: String,
        factory: JsonApiClientFactory,
        folderRepository: any FolderRepository,
        fileRefRepository: any FileRefRepository,
        sourceTag: String,
        epoch: SessionEpoch.Token
    ) async {
        BootTimeline.shared.event(
            BootPhase.featFolderTreeLoad,
            info: "\(sourceTag) network=start"
        )
        do {
            let synced = try await syncFromApi(
                orgId: orgId,
                factory: factory,
                folderRepository: folderRepository,
                fileRefRepository: fileRefRepository,
                epoch: epoch
            )
            BootTimeline.shared.event(
                BootPhase.featFolderTreeLoad,
                info: "\(sourceTag) network=ok folders=\(synced.folders.count) fileRefs=\(synced.fileRefs.count)"
            )
            self.viewState = .loaded(folders: synced.folders, fileRefs: synced.fileRefs)
        } catch is CancellationError {
            BootTimeline.shared.event(
                BootPhase.featFolderTreeLoad,
                info: "\(sourceTag) network=cancelled"
            )
        } catch {
            BootTimeline.shared.event(
                BootPhase.featFolderTreeLoad,
                info: "\(sourceTag) network=failed"
            )
            Self.logger.error(
                "files sync failed: \(error.localizedDescription, privacy: .public)"
            )
            if case .loaded = self.viewState { return }
            self.viewState = .error("feat.files.error.network")
        }
    }

    /// Compact identifier of the load source for the timeline `info`
    /// field. Without it a trace can't tell whether the user opened
    /// the course root, drilled down into a subfolder, or hit the
    /// personal user-root.
    private func timelineSourceTag() -> String {
        switch self.source {
        case .courseRoot: "source=courseRoot"
        case .subfolder: "source=subfolder"
        case .userRoot: "source=userRoot"
        }
    }

    // MARK: - Cache + Sync

    private struct LoadedPair { let folders: [Folder]; let fileRefs: [FileRef] }

    private func loadFromCache(
        orgId: String,
        folderRepository: any FolderRepository,
        fileRefRepository: any FileRefRepository
    ) async throws -> LoadedPair {
        switch self.source {
        case let .courseRoot(courseId):
            let folders = try await folderRepository.roots(
                forRangeId: courseId, orgId: orgId
            )
            return LoadedPair(folders: folders, fileRefs: [])
        case let .userRoot(userId):
            let folders = try await folderRepository.roots(
                forRangeId: userId, orgId: orgId
            )
            return LoadedPair(folders: folders, fileRefs: [])
        case let .subfolder(folderId):
            let folders = try await folderRepository.children(
                ofParent: folderId, orgId: orgId
            )
            let files = try await fileRefRepository.forFolder(
                folderId, orgId: orgId
            )
            return LoadedPair(folders: folders, fileRefs: files)
        }
    }

    private func syncFromApi(
        orgId: String,
        factory: JsonApiClientFactory,
        folderRepository: any FolderRepository,
        fileRefRepository: any FileRefRepository,
        epoch: SessionEpoch.Token
    ) async throws -> LoadedPair {
        let client = try await factory.make(forOrgId: orgId)

        switch self.source {
        case let .courseRoot(courseId):
            let folderResources = try await fetchAll(
                FolderResource.self,
                at: "courses/\(courseId)/folders",
                client: client
            )
            let folders = folderResources.map { Folder.from(resource: $0, orgId: orgId) }
            try SessionEpoch.shared.check(epoch)
            try await folderRepository.upsertAll(folders)
            return LoadedPair(folders: folders, fileRefs: [])

        case let .userRoot(userId):
            let folderResources = try await fetchAll(
                FolderResource.self,
                at: "users/\(userId)/folders",
                client: client
            )
            let folders = folderResources.map { Folder.from(resource: $0, orgId: orgId) }
            try SessionEpoch.shared.check(epoch)
            try await folderRepository.upsertAll(folders)
            // The list holds every level, so a personal folder missing from
            // it is gone. The semester sync does the same for courses.
            try SessionEpoch.shared.check(epoch)
            let removed = try await folderRepository.pruneRange(
                userId, orgId: orgId, keepingIds: Set(folders.map(\.id))
            )
            for folderId in removed {
                try await fileRefRepository.pruneFolder(folderId, orgId: orgId, keepingIds: [])
            }
            return LoadedPair(folders: folders, fileRefs: [])

        case let .subfolder(folderId):
            async let folderResourcesAsync = self.fetchAll(
                FolderResource.self,
                at: "folders/\(folderId)/folders",
                client: client
            )
            async let fileRefResourcesAsync = self.fetchAll(
                FileRefResource.self,
                at: "folders/\(folderId)/file-refs",
                client: client
            )
            let folderResources = try await folderResourcesAsync
            let fileRefResources = try await fileRefResourcesAsync

            let folders = folderResources.map { Folder.from(resource: $0, orgId: orgId) }
            let fileRefs = fileRefResources.compactMap {
                FileRef.from(resource: $0, orgId: orgId, folderId: folderId)
            }
            try SessionEpoch.shared.check(epoch)
            try await folderRepository.upsertAll(folders)
            try SessionEpoch.shared.check(epoch)
            try await fileRefRepository.upsertAll(fileRefs)
            // Server authority – the server is the truth about the
            // folder content. If someone deleted a file in the web UI,
            // it no longer appears in `file-refs`; without a prune it
            // would, however, remain in the cache and therefore stay
            // visible in "recently opened" / "recently provided". The
            // prune after upsert cleans that up.
            try SessionEpoch.shared.check(epoch)
            try await fileRefRepository.pruneFolder(
                folderId,
                orgId: orgId,
                keepingIds: Set(fileRefs.map(\.id))
            )
            return LoadedPair(folders: folders, fileRefs: fileRefs)
        }
    }

    private func fetchAll<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        client: JsonApiClient
    ) async throws -> [R] {
        try await client.collectPages(R.self, at: path)
    }
}
