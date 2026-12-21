//
//  CoursewareReaderModel.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State of one open unit: the tree (asked conditionally on every open),
//  the current page (asked anew on every open), and navigation along the
//  depth-first reading order. Locked pages (`can-visit: false`) and task
//  pages are never loaded – the API would deliver them anyway, but the
//  lock is the lecturer's will. 403/404 drop the page and reload the tree.
//

import Foundation
import Observation
import StudIpCore
import StudIpPlatform

/// What the reader shows for the current page.
enum CoursewarePageState: Equatable {
    case loading
    case loaded(CoursewarePage, isStale: Bool)
    /// `can-visit: false` – lock and "not released yet".
    case locked
    /// `purpose: task` – Courseware tasks open in the web (v1).
    case task
    /// 403/404: "This page is not (or no longer) available".
    case unavailable
    case failed(CoursewareFailure)
}

/// What the reader knows about the tree.
enum CoursewareTreeState: Equatable {
    case loading
    case loaded(CoursewareTree, isStale: Bool)
    case failed(CoursewareFailure)
}

@Observable
@MainActor
final class CoursewareReaderModel {
    typealias LoadTree = @Sendable () async throws -> CoursewareLoaded<CoursewareTree>
    typealias LoadPage = @Sendable (_ id: String) async throws -> CoursewareLoaded<CoursewarePage>

    let context: CoursewareContext
    let unit: CoursewareUnit
    private(set) var treeState: CoursewareTreeState = .loading
    private(set) var pageState: CoursewarePageState = .loading
    private(set) var currentId: String

    private let loadTree: LoadTree
    private let loadPage: LoadPage

    init(context: CoursewareContext, unit: CoursewareUnit, loadTree: @escaping LoadTree, loadPage: @escaping LoadPage) {
        self.context = context
        self.unit = unit
        self.currentId = unit.rootElementId
        self.loadTree = loadTree
        self.loadPage = loadPage
    }

    /// Fixed state for previews and reference renders; loads nothing.
    init(
        context: CoursewareContext,
        unit: CoursewareUnit,
        tree: CoursewareTree,
        currentId: String,
        page: CoursewarePageState
    ) {
        self.context = context
        self.unit = unit
        self.currentId = currentId
        self.treeState = .loaded(tree, isStale: false)
        self.pageState = page
        self.loadTree = { CoursewareLoaded(value: tree, isStale: false) }
        self.loadPage = { _ in throw CoursewareFailure.refused }
    }

    // MARK: - Derived

    var tree: CoursewareTree? {
        if case let .loaded(tree, _) = self.treeState { return tree }
        return nil
    }

    var currentNode: CoursewareNode? {
        self.tree?.node(self.currentId)
    }

    var previous: CoursewareNode? {
        self.tree?.previous(of: self.currentId)
    }

    var next: CoursewareNode? {
        self.tree?.next(of: self.currentId)
    }

    var children: [CoursewareNode] {
        self.tree?.children(of: self.currentId) ?? []
    }

    var ancestors: [CoursewareNode] {
        self.tree?.ancestors(of: self.currentId) ?? []
    }

    /// The current page in the Stud.IP web.
    var webURL: URL? {
        self.context.webURL(unitId: self.unit.id, elementId: self.currentId)
    }

    /// Title of the current page, from the page or the tree.
    var title: String {
        if case let .loaded(page, _) = self.pageState, page.title.isEmpty == false { return page.title }
        return self.currentNode?.title ?? self.unit.title
    }

    // MARK: - Loading

    /// First open: tree, then the root page.
    func start() async {
        await self.refreshTree()
        await self.open(self.currentId)
    }

    /// Opens a page of the tree (previous/next, contents, sub-page, link).
    func open(_ id: String) async {
        self.currentId = id
        if let node = self.tree?.node(id) {
            if node.canVisit == false {
                self.pageState = .locked
                return
            }
            if node.purpose == .task {
                self.pageState = .task
                return
            }
        }
        self.pageState = .loading
        do {
            let loaded = try await self.loadPage(id)
            guard self.currentId == id else { return }
            self.apply(loaded)
        } catch is CancellationError {
            return
        } catch {
            guard self.currentId == id else { return }
            await self.handle(CoursewareFailure.classify(error))
        }
    }

    /// Asks the current page again (retry).
    func reload() async {
        if case .failed = self.treeState { await self.refreshTree() }
        await self.open(self.currentId)
    }

    /// `true` when `id` is a page of this unit's tree (internal links).
    func contains(_ id: String) -> Bool {
        self.tree?.node(id) != nil
    }

    private func apply(_ loaded: CoursewareLoaded<CoursewarePage>) {
        let page = loaded.value
        if page.canVisit == false {
            self.pageState = .locked
        } else if page.purpose == .task {
            self.pageState = .task
        } else {
            self.pageState = .loaded(page, isStale: loaded.isStale)
        }
    }

    private func handle(_ failure: CoursewareFailure) async {
        guard failure == .unavailable else {
            self.pageState = .failed(failure)
            return
        }
        self.pageState = .unavailable
        await self.refreshTree()
    }

    private func refreshTree() async {
        do {
            let loaded = try await self.loadTree()
            self.treeState = .loaded(loaded.value, isStale: loaded.isStale)
        } catch is CancellationError {
            return
        } catch {
            self.treeState = .failed(CoursewareFailure.classify(error))
        }
    }
}

extension CoursewareReaderModel {
    /// Production wiring against the session memory.
    static func live(
        context: CoursewareContext,
        unit: CoursewareUnit,
        dependencies: AppDependencies
    ) -> CoursewareReaderModel {
        let factory = dependencies.jsonApiClientFactory
        let store = dependencies.coursewareStore
        let orgId = context.orgId
        return CoursewareReaderModel(
            context: context,
            unit: unit,
            loadTree: {
                let client = try await factory.make(forOrgId: orgId)
                return try await store.tree(unit: unit, orgId: orgId, client: client)
            },
            loadPage: { id in
                let client = try await factory.make(forOrgId: orgId)
                return try await store.page(id: id, orgId: orgId, client: client)
            }
        )
    }
}
