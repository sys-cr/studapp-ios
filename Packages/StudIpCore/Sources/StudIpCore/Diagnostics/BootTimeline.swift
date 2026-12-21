//
// BootTimeline.swift
// StudIpCore / Diagnostics
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Process-wide singleton that records app-launch / sync-phase
// timing for diagnostics. Each call emits:
//
//   1. An `os_signpost` (event or interval) under category `boot` –
//      visible in Instruments → os_signpost lane.
//   2. A `Logger` message under category `boot.timeline` with a
//      seconds-since-start prefix – visible in Console.app filtered by
//      `subsystem:de.studapp2.open category:boot.timeline`.
//
// The "t=0" anchor is the first access of `BootTimeline.shared`. In
// practice that is the very first line of `StudAppApp.init()`, which
// is close enough to process start for our purposes (a few ms of
// Swift runtime + DI lookup).
//
// Why a singleton: anything else would force every sync service to
// receive an injected recorder. We intentionally trade a bit of
// architectural purity for a tiny instrumentation surface that
// disappears entirely if removed. The class has no app-visible side
// effects and produces no PII output.

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Records boot and sync timing milestones for cold-start diagnostics.
///
/// All methods are thread-safe and cheap (one signpost emission + one
/// log line, both lazily evaluated). Use the recorded data via
/// Instruments (signpost lane) or Console.app (boot.timeline category).
/// `@unchecked Sendable`: stored properties are immutable and thread-safe
/// (`OSSignposter`, `Logger`); the once-set is guarded by `onceLock`.
public final class BootTimeline: @unchecked Sendable {
    /// Token returned by ``beginInterval(_:info:)`` and consumed by
    /// ``endInterval(_:info:)``.
    public struct IntervalToken: Sendable {
        let name: String
        fileprivate let state: OSSignpostIntervalState
        fileprivate let begin: TimeInterval
    }

    /// Singleton accessor. Initialization is lazy and thread-safe; the
    /// first access defines `t=0` for all subsequent log timestamps.
    public static let shared = BootTimeline()

    private let signposter: OSSignposter
    private let logger: Logger
    private let startTime: TimeInterval

    private init() {
        self.signposter = OSSignposter(subsystem: "de.studapp2.open", category: "boot")
        self.logger = Logger(subsystem: "de.studapp2.open", category: "boot.timeline")
        self.startTime = Date.timeIntervalSinceReferenceDate
        self.logger.info("BootTimeline anchor set – t=0")
    }

    /// Emits a point-in-time event. Pair with ``beginInterval(_:info:)``
    /// for durations; use this for "one-shot" milestones like
    /// "first JSON:API request observed".
    public func event(_ name: String, info: String? = nil) {
        let elapsed = self.deltaSeconds()
        let elapsedString = Self.format(elapsed)
        let suffix = info.map { " info=\($0)" } ?? ""
        self.signposter.emitEvent(
            "BootEvent",
            "\(name, privacy: .public)\(suffix, privacy: .public) t=\(elapsedString, privacy: .public)s"
        )
        self.logger.info(
            "[+\(elapsedString, privacy: .public)s] event \(name, privacy: .public)\(suffix, privacy: .public)"
        )
    }

    /// Starts a named interval. Pass the returned token to
    /// ``endInterval(_:info:)`` exactly once.
    public func beginInterval(_ name: String, info: String? = nil) -> IntervalToken {
        let id = self.signposter.makeSignpostID()
        let suffix = info.map { " info=\($0)" } ?? ""
        let state = self.signposter.beginInterval(
            "BootInterval",
            id: id,
            "\(name, privacy: .public)\(suffix, privacy: .public)"
        )
        let now = Date.timeIntervalSinceReferenceDate
        let elapsedString = Self.format(now - self.startTime)
        self.logger.info(
            "[+\(elapsedString, privacy: .public)s] begin \(name, privacy: .public)\(suffix, privacy: .public)"
        )
        return IntervalToken(name: name, state: state, begin: now)
    }

    /// Ends a previously started interval and logs the duration.
    public func endInterval(_ token: IntervalToken, info: String? = nil) {
        let now = Date.timeIntervalSinceReferenceDate
        let duration = now - token.begin
        let elapsedString = Self.format(now - self.startTime)
        let durationString = Self.format(duration)
        let suffix = info.map { " info=\($0)" } ?? ""
        self.signposter.endInterval(
            "BootInterval",
            token.state,
            "\(token.name, privacy: .public) dur=\(durationString, privacy: .public)s\(suffix, privacy: .public)"
        )
        self.logger.info(
            "[+\(elapsedString, privacy: .public)s] end \(token.name, privacy: .public) dur=\(durationString, privacy: .public)s\(suffix, privacy: .public)"
        )
    }

    /// Convenience wrapper around begin/end for async closures.
    @discardableResult
    public func measure<T>(_ name: String, info: String? = nil, _ body: () async throws -> T) async rethrows -> T {
        let token = self.beginInterval(name, info: info)
        do {
            let value = try await body()
            self.endInterval(token)
            return value
        } catch {
            self.endInterval(token, info: "error")
            throw error
        }
    }

    /// Emits the given event the first time it is observed, ignoring
    /// every subsequent call. Used for one-shot milestones such as
    /// "first JSON:API request after launch", where many sites would
    /// otherwise fire the same event repeatedly.
    public func eventOnce(_ name: String, info: String? = nil) {
        self.onceLock.lock()
        let alreadyFired = self.onceFired.contains(name)
        if !alreadyFired {
            self.onceFired.insert(name)
        }
        self.onceLock.unlock()
        guard !alreadyFired else { return }
        self.event(name, info: info)
    }

    // MARK: - Private helpers

    private func deltaSeconds() -> TimeInterval {
        Date.timeIntervalSinceReferenceDate - self.startTime
    }

    private static func format(_ value: TimeInterval) -> String {
        String(format: "%.3f", value)
    }

    // Every access to `onceFired` holds `onceLock`; that is what makes the
    // `@unchecked Sendable` conformance sound.
    private let onceLock = NSLock()
    private var onceFired: Set<String> = []
}

/// Conventional phase names. Using a single namespace keeps the
/// Console.app filter useful (`message contains "sync.event"` finds
/// both begin/end lines) and avoids typos drifting between sites.
public enum BootPhase {
    // MARK: - App-launch milestones

    /// App `init` started.
    public static let appInit = "app.init"
    /// Construction of the app's dependency graph.
    public static let appDepsBuild = "app.deps.build"
    /// `StudAppApp.init` completed – DI graph constructed, but iOS hasn't
    /// yet asked SwiftUI for the scene body. Fires immediately after
    /// `app.deps.build end`. Used to localise the gap between
    /// `app.deps.build end` and `bootstrap begin`.
    public static let appInitReturned = "app.init.returned"
    /// First evaluation of `StudAppApp.body` – iOS asked SwiftUI for
    /// the scene. Anything between this and `app.init.returned` is
    /// pure iOS-lifecycle / scene-connect overhead.
    public static let sceneFirstBodyEval = "app.scene.first_body_eval"
    /// First evaluation of `RootView.body`. Anything between this and
    /// `app.scene.first_body_eval` is SwiftUI environment + State
    /// initialiser overhead.
    public static let rootFirstBodyEval = "root.first_body_eval"
    /// `RootView.task` actually started running. SwiftUI schedules
    /// `.task` modifiers via the runloop – the gap between
    /// `root.first_body_eval` and `root.task_start` is the time iOS
    /// holds the launch screen before handing execution to user code.
    public static let rootTaskStart = "root.task_start"
    /// Overall bootstrap of the root view.
    public static let bootstrap = "bootstrap"
    /// Restoring a persisted session during bootstrap.
    public static let sessionRestore = "bootstrap.session_restore"
    /// Login UI shown because no session could be restored.
    public static let loginUIPresented = "bootstrap.login_ui_presented"
    /// Main tab UI shown after a session is available.
    public static let mainTabPresented = "bootstrap.main_tab_presented"
    /// First render of the home screen.
    public static let homeFirstRender = "home.first_render"

    // MARK: - Login / Auth

    /// Fetch of the organization directory.
    public static let orgDirectoryFetch = "org_directory.fetch"
    /// OAuth authorization flow.
    public static let oauthFlow = "oauth.flow"
    /// New session persisted after login.
    public static let sessionSaved = "bootstrap.session_saved"

    /// Network
    public static let firstJsonApiRequest = "jsonapi.first_request"

    // MARK: - Logout

    /// Session teardown on sign-out or university switch.
    public static let logout = "logout"
    /// One step of the teardown; the info carries its name.
    public static let logoutStep = "logout.step"

    // MARK: - Sync branches

    /// Event sync branch.
    public static let syncEvent = "sync.event"
    /// Announcement sync branch.
    public static let syncAnnouncement = "sync.announcement"
    /// Message sync branch.
    public static let syncMessage = "sync.message"
    /// Folder sync branch.
    public static let syncFolder = "sync.folder"
    /// File reference sync branch.
    public static let syncFileRef = "sync.fileref"
    /// Semester sync branch.
    public static let syncSemester = "sync.semester"
    /// Schedule sync branch.
    public static let syncSchedule = "sync.schedule"
    /// Course color sync branch.
    public static let syncColor = "sync.color"

    /// User-foreground tap on the "Verzeichnis" view in CourseDetail
    /// (or `FilesTab`'s folder drill-down). Distinct from
    /// ``syncFileRef`` (which is the background semester pull) so a
    /// trace can show whether a hang is in the cache lookup, the
    /// per-folder network pull, or rendering – independent of any
    /// background syncs running in parallel.
    public static let featFolderTreeLoad = "feat.folder_tree.load"

    /// User-foreground load of the course catalogue (
    /// catalogue tree). Captures the `study-areas/.../children` pull
    /// plus the per-node `courseinfo` prune so a trace can see
    /// whether the spinner stays because the children list is slow,
    /// the prune is slow, or render is blocked.
    public static let featCatalogueBrowse = "feat.catalogue.browse"

    /// MainTabView startup checkpoints. Fine-grained events between each
    /// `await` in `onAppear()` localise which step blocks between the
    /// `/users/me` response and `home.first_render`.
    public static let mainTabOnAppear = "mainTab.onAppear"
    /// Main tab loaded the user's avatar.
    public static let mainTabAvatarLoaded = "mainTab.avatar_loaded"
    /// Main tab created its view models.
    public static let mainTabVMsEnsured = "mainTab.vms_ensured"
    /// Main tab has the home view model ready.
    public static let mainTabHomeVMReady = "mainTab.home_vm_ready"

    /// AppDependencies build sub-phases. Splitting the umbrella interval
    /// `app.deps.build` into checkpoint events shows which step actually
    /// burns the time (auth-service init, Core Data container,
    /// JSON-API factory, etc.).
    public static let appDepsAuthService = "app.deps.auth_service"
    /// Dependency build step: persistence container.
    public static let appDepsPersistence = "app.deps.persistence"
    /// Dependency build step: repositories.
    public static let appDepsRepositories = "app.deps.repositories"
    /// Dependency build step: services.
    public static let appDepsServices = "app.deps.services"

    /// One evaluation of the sign-in screen's body: tells whether a state
    /// change reached the view.
    public static let featLoginBodyEval = "feat.login.body_eval"
}
