//
// StudyAreaResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API resource for the Stud.IP study-area tree (Fakultät →
// Institut → Lehrgebiet → …). Drives the catalogue tab's
// "Verzeichnis durchklicken"-Pfad.
//
// Endpoints (Stud.IP 6.x):
//
//   GET /study-areas/root/children      – top-level study areas
//   GET /study-areas/{id}/children      – drill-down
//   GET /study-areas/{id}/courses       – leaf courses
//
// **Wire format gotcha.** Stud.IP 6.x serialises study-area rows
// through `JsonApi/Schemas/TreeNode.php` (not the older
// `StudyArea.php` schema). The response carries `type: "tree-node"`
// with attributes:
//   id, name, description, description-formatted, has-children,
//   ancestors, classname, visible, editable, assignable
// The legacy `info`, `priority` and `type-name` fields are gone –
// they exist in the source-code schema but the server only emits
// them when the resource is reached via a route registered to the
// old schema, which 6.x no longer does. The decoder therefore
// accepts the modern shape and treats every legacy field as
// optional (default-filled), so prior fixture-based tests and a
// hypothetical 6.0 fallback both stay compatible.
//
// The top-level `id` from the server is namespaced as
// `StudipStudyArea_<hex>`; the raw hex sits in `attributes.id`.
// `JsonApiClient.decodeResource(...)` merges attributes over the
// top-level id, so this struct's `id` ends up as the raw hex –
// which is exactly what we need for the `/study-areas/<hex>/...`
// routes.
//

import Foundation

/// Incoming JSON:API resource for a Stud.IP study area.
///
/// **Note on `Self.type`:** the wire `type` is `"tree-node"` on
/// 6.x; the decoder does not enforce the field, so the static
/// value is informational and stays at `"study-areas"` to match
/// the route prefix (`/study-areas`) the rest of the code calls.
public struct StudyAreaResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "study-areas"

    /// Stud.IP study area ID.
    public let id: String

    /// Display name of the node, e.g. "Fakultät für Mathematik &
    /// Informatik".
    public let name: String

    /// Optional descriptive text. Often empty for inner nodes;
    /// sometimes carries a study-program description on leaves.
    /// (`description` on the TreeNode wire, `info` on the
    /// legacy StudyArea wire.)
    public let description: String

    /// `true` when the node has at least one child node. Drives the
    /// chevron-vs-leaf decision in the UI.
    public let hasChildren: Bool

    /// Whether courses may actually be assigned to this node.
    /// Defaults to `true` because the older schema doesn't carry
    /// the field. Has-children + assignable together select which
    /// drill-down operation we run next (children vs. courses).
    public let assignable: Bool

    /// Whether the institution's Stud.IP admin marked the node as
    /// visible. Hidden nodes are filtered out client-side. Defaults
    /// to `true` for the legacy wire that doesn't expose it.
    public let visible: Bool

    /// Creates a study area resource from decoded values.
    public init(
        id: String,
        name: String,
        description: String = "",
        hasChildren: Bool = false,
        assignable: Bool = true,
        visible: Bool = true
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.hasChildren = hasChildren
        self.assignable = assignable
        self.visible = visible
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        // Stud.IP 6.0/6.1 emitted `info`; 6.x emits `description`.
        // We accept either so the decoder survives a re-introduction
        // of the legacy field in a future minor release without
        // throwing.
        case info
        case hasChildren = "has-children"
        case assignable
        case visible
    }

    /// Decodes the node, accepting both the current and the legacy wire format.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        // Prefer 6.x `description`; fall back to the legacy `info`.
        if let value = try c.decodeIfPresent(String.self, forKey: .description) {
            self.description = value
        } else {
            self.description = try c.decodeIfPresent(String.self, forKey: .info) ?? ""
        }
        self.hasChildren = try c.decodeIfPresent(Bool.self, forKey: .hasChildren) ?? false
        self.assignable = try c.decodeIfPresent(Bool.self, forKey: .assignable) ?? true
        self.visible = try c.decodeIfPresent(Bool.self, forKey: .visible) ?? true
    }
}
