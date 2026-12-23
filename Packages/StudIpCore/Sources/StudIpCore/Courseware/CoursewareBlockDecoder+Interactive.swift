//
//  CoursewareBlockDecoder+Interactive.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decoding of chart, gallery, dialog cards, before/after, image map and
//  canvas. As everywhere in the decoder, a missing or malformed field
//  never fails the page; a block the app cannot show becomes a fallback.
//

import Foundation

extension CoursewareBlockDecoder {
    static func chart(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        let entries = (payload["content"] as? [[String: Any]] ?? [])
            .prefix(CoursewareChart.maxEntries)
            .compactMap { item -> CoursewareChart.Entry? in
                guard let value = CoursewareValue.double(item["value"]) else { return nil }
                let name = CoursewareValue.plain(item["color"]).lowercased()
                return CoursewareChart.Entry(
                    label: String(CoursewareValue.plain(item["label"]).prefix(200)),
                    value: value,
                    color: CoursewareChart.colors[name] ?? CoursewareChart.colors["blue"] ?? "#3498db"
                )
            }
        guard entries.isEmpty == false else { return context.fallback() }
        return .chart(CoursewareChart(
            title: CoursewareValue.plain(payload["label"]),
            kind: CoursewareChart.Kind(rawValue: (payload["type"] as? String) ?? "") ?? .bar,
            entries: entries
        ))
    }

    /// Pictures the instance listed with the block; hidden folders list none.
    static func gallery(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        let pictures = (payload["files"] as? [[String: Any]] ?? []).compactMap { raw -> CoursewareGallery.Picture? in
            guard let id = self.validFileId(raw["id"]) else { return nil }
            let attributes = raw["attributes"] as? [String: Any] ?? [:]
            let mime = CoursewareValue.plain(attributes["mime-type"]).lowercased()
            guard mime.isEmpty || mime.hasPrefix("image/") else { return nil }
            return CoursewareGallery.Picture(
                id: id,
                name: PathSanitizer.sanitizeName(CoursewareValue.plain(attributes["name"])),
                description: CoursewareValue.plain(attributes["description"])
            )
        }
        guard pictures.isEmpty == false else { return context.fallback() }
        return .gallery(CoursewareGallery(
            layout: CoursewareGallery.Layout(rawValue: (payload["layout"] as? String) ?? "") ?? .carousel,
            pictures: pictures,
            showsNames: CoursewareValue.bool(payload["show_filenames"]) ?? false,
            showsDescriptions: CoursewareValue.bool(payload["show_description"]) ?? false
        ))
    }

    static func dialogCards(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        let cards = (payload["cards"] as? [[String: Any]] ?? []).enumerated().map { offset, card in
            CoursewareDialogCard(
                id: offset,
                frontText: CoursewareValue.plain(card["front_text"]),
                frontImage: self.validFileId(card["front_file_id"]),
                backText: CoursewareValue.plain(card["back_text"]),
                backImage: self.validFileId(card["back_file_id"])
            )
        }
        .filter { $0.frontText.isEmpty == false || $0.frontImage != nil || $0.backText.isEmpty == false }
        guard cards.isEmpty == false else { return context.fallback() }
        return .dialogCards(cards)
    }

    /// Only two pictures from the file store compare natively; web
    /// pictures are not loaded, so such a block opens the web.
    static func beforeAfter(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        guard (payload["before_source"] as? String) == "studip", (payload["after_source"] as? String) == "studip",
              let before = self.validFileId(payload["before_file_id"]),
              let after = self.validFileId(payload["after_file_id"])
        else { return context.fallback() }
        return .comparison(CoursewareComparison(before: before, after: after))
    }

    static func imageMap(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        guard let image = self.validFileId(payload["file_id"]) else { return context.fallback() }
        let areas = (payload["shapes"] as? [[String: Any]] ?? [])
            .prefix(CoursewareImageMap.maxAreas)
            .compactMap(self.area)
        return .imageMap(CoursewareImageMap(image: image, areas: areas))
    }

    static func canvas(_ payload: [String: Any], _: Context) -> CoursewareBlockContent {
        let image = CoursewareValue.bool(payload["image"]) == true ? self.validFileId(payload["file_id"]) : nil
        return .canvas(CoursewareCanvas(title: CoursewareValue.plain(payload["title"]), image: image))
    }

    // MARK: - Image map areas

    private static func area(_ shape: [String: Any]) -> CoursewareImageMap.Area? {
        let data = shape["data"] as? [String: Any] ?? [:]
        func number(_ key: String) -> Double? {
            CoursewareValue.double(data[key]).flatMap { $0.isFinite && abs($0) < 100_000 ? $0 : nil }
        }
        let outline: CoursewareImageMap.Outline? = switch shape["type"] as? String {
        case "rect":
            number("X").flatMap { x in
                number("Y").flatMap { y in
                    number("width")
                        .flatMap { width in number("height").map { .rect(x: x, y: y, width: width, height: $0) } }
                }
            }
        case "arc":
            number("centerX").flatMap { cx in
                number("centerY")
                    .flatMap { cy in number("radius").map { .circle(centerX: cx, centerY: cy, radius: $0) } }
            }
        case "ellipse":
            number("X").flatMap { cx in
                number("Y").flatMap { cy in
                    number("radiusX").flatMap { rx in
                        number("radiusY").map { .ellipse(centerX: cx, centerY: cy, radiusX: rx, radiusY: $0) }
                    }
                }
            }
        default:
            nil
        }
        guard let outline else { return nil }
        let fillName = CoursewareValue.plain(data["color"]).lowercased()
        let textName = CoursewareValue.plain(data["textcolor"]).lowercased()
        let defaultText = CoursewareImageMap.darkFills.contains(fillName) ? "#ffffff" : "#000000"
        return CoursewareImageMap.Area(
            outline: outline,
            fill: CoursewareImageMap.colors[fillName],
            // The web writes no text on a transparent area.
            text: fillName == "transparent" ? "" : String(CoursewareValue.plain(data["text"]).prefix(200)),
            textColor: CoursewareImageMap.colors[textName] ?? defaultText,
            title: String(CoursewareValue.plain(shape["title"]).prefix(200)),
            target: self.target(shape)
        )
    }

    private static func target(_ shape: [String: Any]) -> CoursewareImageMap.Target {
        if (shape["link_type"] as? String) == "internal" {
            guard let page = CoursewareValue.string(shape["target_internal"]), CoursewareIds.isValidNumeric(page)
            else { return .none }
            return .page(page)
        }
        let address = (CoursewareValue.string(shape["target_external"]) ?? "").trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: String(address.prefix(2_048))),
              ExternalLinkSanitizer.isSafe(url) else { return .none }
        return .external(url)
    }

    /// A 32-hex file-ref id or `nil`.
    static func validFileId(_ raw: Any?) -> String? {
        guard let id = CoursewareValue.string(raw), CoursewareIds.isValidFileId(id) else { return nil }
        return id
    }
}
