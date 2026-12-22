//
//  CoursewareDecoder.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decodes the three Courseware answers – unit list, page tree, page – from
//  raw JSON:API documents. Courseware payloads are free-form per block
//  type, so this works on `JSONSerialization` dictionaries instead of the
//  `Decodable` resource path. Every record with an id that breaks the id
//  rules is dropped; nothing is ever built from it.
//

import Foundation

/// A decoded JSON:API document: primary data, `included`, `links.next`.
struct CoursewareDocument {
    let primary: [[String: Any]]
    let included: [[String: Any]]
    let next: String?

    init(data: Data) throws {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw CoursewareDecodingError.notJsonApi
        }
        if let many = root["data"] as? [[String: Any]] {
            self.primary = many
        } else if let one = root["data"] as? [String: Any] {
            self.primary = [one]
        } else {
            throw CoursewareDecodingError.notJsonApi
        }
        self.included = root["included"] as? [[String: Any]] ?? []
        self.next = (root["links"] as? [String: Any])?["next"] as? String
    }
}

/// The answer was not a usable JSON:API document ("rejected content").
public enum CoursewareDecodingError: Error, Equatable, Sendable {
    case notJsonApi
    case missingRoot
}

/// One raw resource object with typed accessors.
struct CoursewareResource {
    let type: String
    let id: String
    let attributes: [String: Any]
    let relationships: [String: Any]
    let meta: [String: Any]

    init?(_ raw: [String: Any]) {
        guard let type = raw["type"] as? String, let id = CoursewareValue.string(raw["id"]) else { return nil }
        self.type = type
        self.id = id
        self.attributes = raw["attributes"] as? [String: Any] ?? [:]
        self.relationships = raw["relationships"] as? [String: Any] ?? [:]
        self.meta = raw["meta"] as? [String: Any] ?? [:]
    }

    /// Id of a to-one relationship.
    func related(_ name: String) -> String? {
        let data = (self.relationships[name] as? [String: Any])?["data"] as? [String: Any]
        return CoursewareValue.string(data?["id"])
    }

    /// Ids of a to-many relationship, in server order.
    func relatedMany(_ name: String) -> [String] {
        let data = (self.relationships[name] as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return data.compactMap { CoursewareValue.string($0["id"]) }
    }

    var position: Int {
        CoursewareValue.int(self.attributes["position"]) ?? 0
    }

    var payload: [String: Any] {
        self.attributes["payload"] as? [String: Any] ?? [:]
    }

    /// `can-visit` as attribute or meta; missing counts as visitable – the
    /// instance only sends pages the person may read.
    var canVisit: Bool {
        CoursewareValue.bool(self.attributes["can-visit"]) ?? CoursewareValue.bool(self.meta["can-visit"]) ?? true
    }
}

enum CoursewareDecoder {
    static let unitType = "courseware-units"
    static let elementType = "courseware-structural-elements"
    static let containerType = "courseware-containers"
    static let blockType = "courseware-blocks"

    // MARK: - Units

    /// Units with their root page from `included`. Units without a valid id
    /// or without their root page in the answer are dropped.
    static func units(primary: [[String: Any]], included: [[String: Any]]) -> [CoursewareUnit] {
        let elements = Dictionary(
            included.compactMap(CoursewareResource.init).filter { $0.type == Self.elementType }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return primary.compactMap(CoursewareResource.init)
            .filter { $0.type == Self.unitType && CoursewareIds.isValidNumeric($0.id) }
            .compactMap { unit -> CoursewareUnit? in
                guard let rootId = unit.related("structural-element"), CoursewareIds.isValidNumeric(rootId),
                      let root = elements[rootId]
                else { return nil }
                if let canRead = CoursewareValue.bool(unit.attributes["can-read"]), canRead == false { return nil }
                let config = unit.attributes["config"] as? [String: Any] ?? [:]
                return CoursewareUnit(
                    id: unit.id,
                    position: unit.position,
                    rootElementId: rootId,
                    title: CoursewareValue.plain(root.attributes["title"]),
                    description: Self.shortened(CoursewareValue.plain(root.payload["description"])),
                    isSequential: CoursewareValue.bool(config["sequential_progression"]) ?? false,
                    rootCanVisit: root.canVisit
                )
            }
            .sorted { lhs, rhs in
                lhs.position != rhs.position ? lhs.position < rhs.position : (Int(lhs.id) ?? 0) < (Int(rhs.id) ?? 0)
            }
    }

    static func shortened(_ text: String) -> String {
        guard text.count > CoursewareLimits.maxDescriptionLength else { return text }
        return String(text.prefix(CoursewareLimits.maxDescriptionLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - Tree

    /// Pages of `descendants` (or the root itself) as tree nodes.
    static func nodes(_ raw: [[String: Any]]) -> [CoursewareNode] {
        raw.compactMap(CoursewareResource.init)
            .filter { $0.type == self.elementType && CoursewareIds.isValidNumeric($0.id) }
            .map(self.node)
    }

    static func node(_ resource: CoursewareResource) -> CoursewareNode {
        let parent = resource.related("parent").flatMap { CoursewareIds.isValidNumeric($0) ? $0 : nil }
        return CoursewareNode(
            id: resource.id,
            parentId: parent,
            title: CoursewareValue.plain(resource.attributes["title"]),
            position: resource.position,
            purpose: CoursewarePurpose(raw: resource.attributes["purpose"] as? String),
            canVisit: resource.canVisit,
            isLink: CoursewareValue.bool(resource.attributes["is-link"]) ?? false
        )
    }

    // MARK: - Page

    /// One page with its containers and blocks.
    static func page(_ document: CoursewareDocument, instanceHost: String?) throws -> CoursewarePage {
        guard let element = document.primary.first.flatMap(CoursewareResource.init),
              element.type == Self.elementType, CoursewareIds.isValidNumeric(element.id)
        else { throw CoursewareDecodingError.missingRoot }
        let resources = document.included.compactMap(CoursewareResource.init)
        let blocks = resources.filter { $0.type == Self.blockType && CoursewareIds.isValidNumeric($0.id) }
        let blocksByContainer = Dictionary(grouping: blocks) { $0.related("container") ?? "" }
        let containers = resources
            .filter { $0.type == Self.containerType && CoursewareIds.isValidNumeric($0.id) }
            .filter { container in
                let owner = container.related("structural-element")
                return owner == nil || owner == element.id
            }
            .sorted { lhs, rhs in
                lhs.position != rhs.position ? lhs.position < rhs.position : (Int(lhs.id) ?? 0) < (Int(rhs.id) ?? 0)
            }
        var budget = CoursewareLimits.maxBlocksPerPage
        var decoded: [CoursewareContainer] = []
        var omitted = 0
        for container in containers {
            let built = Self.container(
                container,
                blocks: blocksByContainer[container.id] ?? [],
                budget: &budget,
                omitted: &omitted,
                instanceHost: instanceHost
            )
            decoded.append(built)
        }
        return CoursewarePage(
            id: element.id,
            title: CoursewareValue.plain(element.attributes["title"]),
            canVisit: element.canVisit,
            purpose: CoursewarePurpose(raw: element.attributes["purpose"] as? String),
            isLink: CoursewareValue.bool(element.attributes["is-link"]) ?? false,
            containers: decoded.filter { $0.sections.isEmpty == false },
            omittedBlockCount: omitted
        )
    }

    /// A container with its sections. Block order comes from
    /// `payload.sections[].blocks`; blocks missing there follow by
    /// `position` in the last section.
    private static func container(
        _ container: CoursewareResource,
        blocks: [CoursewareResource],
        budget: inout Int,
        omitted: inout Int,
        instanceHost: String?
    ) -> CoursewareContainer {
        let kind = CoursewareContainerKind(rawValue: container.attributes["container-type"] as? String ?? "") ?? .list
        let visible = blocks.filter { CoursewareValue.bool($0.attributes["visible"]) ?? true }
        let byId = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rawSections = container.payload["sections"] as? [[String: Any]] ?? []
        var placed: Set<String> = []
        var groups: [(name: String, ids: [String])] = rawSections.map { section in
            let ids = (section["blocks"] as? [Any] ?? []).compactMap(CoursewareValue.string)
                .filter { byId[$0] != nil && placed.insert($0).inserted }
            return (CoursewareValue.plain(section["name"]), ids)
        }
        let rest = visible.filter { placed.contains($0.id) == false }
            .sorted { lhs, rhs in
                lhs.position != rhs.position ? lhs.position < rhs.position : (Int(lhs.id) ?? 0) < (Int(rhs.id) ?? 0)
            }
            .map(\.id)
        if rest.isEmpty == false {
            if groups.isEmpty { groups.append(("", rest)) } else { groups[groups.count - 1].ids += rest }
        }
        var sections: [CoursewareSection] = []
        for group in groups {
            var decoded: [CoursewareBlock] = []
            for id in group.ids {
                guard let raw = byId[id] else { continue }
                guard budget > 0 else {
                    omitted += 1
                    continue
                }
                budget -= 1
                decoded.append(CoursewareBlockDecoder.block(raw, instanceHost: instanceHost))
            }
            if decoded.isEmpty == false {
                sections.append(CoursewareSection(name: group.name, blocks: decoded))
            }
        }
        let width = CoursewareContainer.Width(rawValue: container.payload["colspan"] as? String ?? "") ?? .full
        return CoursewareContainer(id: container.id, kind: kind, sections: sections, width: width)
    }
}
