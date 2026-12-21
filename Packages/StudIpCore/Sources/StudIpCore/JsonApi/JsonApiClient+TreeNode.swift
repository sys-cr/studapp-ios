//
//  JsonApiClient+TreeNode.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Aggregate-count helper for the tree-node browse path. Stud.IP
//  exposes `GET /tree-node/<id>/courseinfo` as a *non-JSON:API*
//  endpoint (route: `NonJsonApiController` in
//  `JsonApi/Routes/Tree/CourseInfoOfTreeNode.php`) that returns a
//  plain `{ "courses": N }` body. The catalogue browse tree uses
//  it to prune branches that contain no enrollable courses (or no
//  courses in the active semester) before they ever reach the UI.
//

import Foundation

public extension JsonApiClient {
    /// Returns the recursive course count for a Stud.IP tree-node.
    ///
    /// `treeNodeId` is the namespaced JSON:API id Stud.IP uses
    /// across tree types – e.g. `"StudipStudyArea_<hex>"` for a
    /// study area, `"MvvModule_<hex>"` for an MVV module. The
    /// catalogue's study-area browse always uses the
    /// `StudipStudyArea_` prefix; helper is generic so a future
    /// MVV browse can reuse it without another round-trip.
    ///
    /// - Parameters:
    ///   - treeNodeId: prefixed id (`<classname>_<rawId>`).
    ///   - semesterId: optional `filter[semester]` value; pass
    ///     `nil` for the global count.
    /// - Returns: the integer count from `{ "courses": N }`.
    /// - Throws: `JsonApiError` on transport, status >= 400, or
    ///   malformed payload (missing `"courses"` key).
    func fetchTreeNodeCourseCount(
        treeNodeId: String,
        semesterId: String? = nil
    ) async throws -> Int {
        var filters: [String: String] = [:]
        if let semesterId {
            filters["semester"] = semesterId
        }
        let url = try Self.buildURL(
            base: self.baseURL,
            // `tree-node/<id>` – the path is encoded by URLComponents
            // via `appendingPathComponent`, which already percent-
            // encodes the underscore-prefix safely.
            path: "tree-node/\(treeNodeId)/courseinfo",
            filters: filters,
            includes: [],
            pageSize: nil
        )

        return try await Self.decodeCourseInfoCount(from: self.getRaw(url))
    }

    /// Internal exposure for tests + the catalogue VM. Decodes
    /// the minimal `{ "courses": N }` payload – anything else
    /// raises a `JsonApiError`. A count that is not a whole,
    /// non-negative number that fits an `Int` (`1e300`, `-3`,
    /// `2.5`, `"NaN"`) is treated like a missing one.
    static func decodeCourseInfoCount(from data: Data) throws -> Int {
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let count = self.courseCount(obj?["courses"]), count >= 0 else {
            throw JsonApiError(
                status: -1,
                code: "decode",
                title: "tree-node courseinfo: 'courses' field missing or non-numeric"
            )
        }
        return count
    }

    /// `raw` as an `Int` when it holds one exactly; `nil` for fractions,
    /// non-finite values and numbers outside the `Int` range.
    private static func courseCount(_ raw: Any?) -> Int? {
        switch raw {
        case let int as Int: int
        case let double as Double: double.isFinite ? Int(exactly: double) : nil
        case let string as String: Int(string)
        default: nil
        }
    }
}
