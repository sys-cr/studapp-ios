//
//  CoursewareTree.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The page tree of a unit, built from `descendants` (parents via
//  `relationships.parent`). Siblings are ordered by `position`; reading
//  order is the depth-first walk, as in the web: previous/next page follow
//  it. Pages whose parent the instance filtered out are unreachable and
//  dropped – the instance decides what is readable.
//

import Foundation

/// A unit's pages, with depth-first reading order.
public struct CoursewareTree: Hashable, Sendable {
    /// Id of the root page.
    public let rootId: String
    /// Every reachable page, root first, in depth-first order.
    public let order: [CoursewareNode]
    /// `true` when the instance delivered more pages than
    /// ``CoursewareLimits/maxTreeNodes``; the contents then end with the web.
    public let isTruncated: Bool

    private let indexById: [String: Int]
    private let childrenById: [String: [String]]
    private let depthById: [String: Int]

    /// Builds the tree.
    ///
    /// - Parameters:
    ///   - root: The unit's root page.
    ///   - descendants: Every page below it as the instance delivered them.
    ///   - isTruncated: The instance delivered more pages than were kept.
    public init(root: CoursewareNode, descendants: [CoursewareNode], isTruncated: Bool = false) {
        var children: [String: [CoursewareNode]] = [:]
        for node in descendants where node.id != root.id {
            guard let parent = node.parentId else { continue }
            children[parent, default: []].append(node)
        }
        for key in children.keys {
            children[key]?.sort { lhs, rhs in
                lhs.position != rhs.position ? lhs.position < rhs.position : Self.idOrder(lhs.id, rhs.id)
            }
        }
        var order: [CoursewareNode] = []
        var depth: [String: Int] = [:]
        var visited: Set<String> = []
        // Iterative pre-order walk; a cycle in hostile data cannot recurse forever.
        var stack: [(CoursewareNode, Int)] = [(root, 0)]
        while let (node, level) = stack.popLast() {
            guard visited.insert(node.id).inserted else { continue }
            order.append(node)
            depth[node.id] = level
            for child in (children[node.id] ?? []).reversed() {
                stack.append((child, level + 1))
            }
        }
        self.rootId = root.id
        self.order = order
        self.isTruncated = isTruncated
        self.depthById = depth
        self.indexById = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1.id, $0) })
        self.childrenById = children.mapValues { $0.map(\.id) }.filter { visited.contains($0.key) }
    }

    /// The root page.
    public var root: CoursewareNode? {
        self.order.first
    }

    /// The page with `id`, if it is in the tree.
    public func node(_ id: String) -> CoursewareNode? {
        self.indexById[id].map { self.order[$0] }
    }

    /// Direct children of `id` in `position` order.
    public func children(of id: String) -> [CoursewareNode] {
        (self.childrenById[id] ?? []).compactMap { self.node($0) }
    }

    /// Depth below the root (root = 0).
    public func depth(of id: String) -> Int {
        self.depthById[id] ?? 0
    }

    /// The page before `id` in reading order.
    public func previous(of id: String) -> CoursewareNode? {
        guard let index = self.indexById[id], index > 0 else { return nil }
        return self.order[index - 1]
    }

    /// The page after `id` in reading order.
    public func next(of id: String) -> CoursewareNode? {
        guard let index = self.indexById[id], index + 1 < self.order.count else { return nil }
        return self.order[index + 1]
    }

    /// The pages from the root down to the parent of `id`.
    public func ancestors(of id: String) -> [CoursewareNode] {
        var chain: [CoursewareNode] = []
        var cursor = self.node(id)?.parentId
        while let current = cursor, let node = self.node(current), chain.count < self.order.count {
            chain.append(node)
            cursor = node.parentId
        }
        return chain.reversed()
    }

    /// Numeric ids compare as numbers, so `10` follows `9`.
    private static func idOrder(_ lhs: String, _ rhs: String) -> Bool {
        if let left = Int(lhs), let right = Int(rhs) { return left < right }
        return lhs < rhs
    }
}
