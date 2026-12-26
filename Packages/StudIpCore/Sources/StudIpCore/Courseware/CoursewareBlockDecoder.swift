//
//  CoursewareBlockDecoder.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Turns one `courseware-blocks` resource into what the app shows for it,
//  following the Courseware block table. Payload fields come from each
//  type's `initialPayload()`; booleans arrive as `"true"`/`"false"` or as
//  JSON booleans and both count. Text other than `text` is plain text
//  only. A missing or malformed field never fails the page – the block
//  becomes a fallback row that opens the web.
//

import Foundation

enum CoursewareBlockDecoder {
    private typealias Decode = (_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent

    struct Context {
        let type: String
        let title: String
        let instanceHost: String?

        func fallback(_ reason: CoursewareFallback.Reason = .needsWeb, text: String = "") -> CoursewareBlockContent {
            .fallback(CoursewareFallback(reason: reason, blockType: self.type, text: text))
        }
    }

    /// Longest raw string kept from a payload (code, URLs).
    static let maxFieldLength = 64 * 1_024

    private static let decoders: [String: Decode] = [
        "text": Self.text,
        "headline": Self.headline,
        "link": Self.link,
        "document": Self.document,
        "download": Self.download,
        "audio": Self.audio,
        "video": Self.video,
        "key-point": Self.keyPoint,
        "code": Self.code,
        "date": Self.date,
        "typewriter": Self.typewriter,
        "table-of-contents": { payload, context in
            .tableOfContents(title: Self.first(CoursewareValue.plain(payload["title"]), context.title))
        },
        "timeline": Self.timeline,
        "folder": Self.folder,
        "confirm": { payload, _ in
            .confirm(text: CoursewareValue.plain(payload["text"]).trimmingCharacters(in: .whitespacesAndNewlines))
        },
        "blubber": Self.blubber,
        "embed": Self.embed,
        "iframe": Self.iframe,
        "chart": Self.chart,
        "gallery": Self.gallery,
        "dialog-cards": Self.dialogCards,
        "before-after": Self.beforeAfter,
        "image-map": Self.imageMap,
        "canvas": Self.canvas
    ]

    /// Decodes a block; unknown types become an `unsupportedType` fallback.
    static func block(_ resource: CoursewareResource, instanceHost: String?) -> CoursewareBlock {
        let type = (resource.attributes["block-type"] as? String) ?? ""
        let title = CoursewareValue.plain(resource.attributes["title"])
        let context = Context(type: type, title: title, instanceHost: instanceHost)
        let decoder = self.isListTooLong(resource.payload) ? { $1.fallback() } : self.decoders[type]
        let content = decoder.map { $0(resource.payload, context) } ?? context.fallback(.unsupportedType)
        return CoursewareBlock(id: resource.id, type: type, title: title, content: content)
    }

    private static func isListTooLong(_ payload: [String: Any]) -> Bool {
        ["items", "files", "cards"].contains {
            (payload[$0] as? [Any] ?? []).count > CoursewareLimits.maxListEntries
        }
    }

    // MARK: - Text and headings

    private static func text(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        guard let html = payload["text"] as? String else { return .text(CoursewareRichText(html: "")) }
        return .text(CoursewareRichText.parse(html, instanceHost: context.instanceHost))
    }

    private static func headline(_ payload: [String: Any], _: Context) -> CoursewareBlockContent {
        let color = Self.hex(payload["background_color"]) ?? CoursewarePalette.studipBlue
        let background: CoursewareHeadline.Background = switch payload["background_type"] as? String {
        case "gradient":
            .gradient(CoursewareValue.plain(payload["gradient"]).isEmpty
                ? "color-blue" : String(CoursewareValue.plain(payload["gradient"]).prefix(40)))
        case "image":
            // Stock images are no file refs; they keep the colour.
            if (payload["background_image_type"] as? String) != "stock-images",
               let fileId = Self.fileId(payload["background_image_id"]) {
                .image(fileId: fileId, fallback: color)
            } else {
                .color(color)
            }
        case "structural-element-image":
            .color(CoursewarePalette.studipBlue)
        default:
            .color(color)
        }
        return .headline(CoursewareHeadline(
            title: CoursewareValue.plain(payload["title"]),
            subtitle: CoursewareValue.plain(payload["subtitle"]),
            secondSubtitle: CoursewareValue.plain(payload["second_subtitle"]),
            style: CoursewareHeadline.Style(rawValue: (payload["style"] as? String) ?? "") ?? .bigIconBefore,
            height: CoursewareHeadline.Height(rawValue: (payload["height"] as? String) ?? "") ?? .half,
            background: background,
            textColor: Self.hex(payload["text_color"]) ?? "#ffffff",
            textBackgroundColor: Self.hex(payload["text_background_color"]) ?? "#000000",
            icon: Self.icon(payload["icon"])
        ))
    }

    private static func keyPoint(_ payload: [String: Any], _: Context) -> CoursewareBlockContent {
        .keyPoint(CoursewareKeyPoint(
            text: CoursewareValue.plain(payload["text"]),
            icon: self.icon(payload["icon"]),
            color: self.paletteColor(payload["color"]) ?? "#000000"
        ))
    }

    private static func typewriter(_ payload: [String: Any], _: Context) -> CoursewareBlockContent {
        let delays = CoursewareTypewriter.delays
        // Clamped before converting: the author's value may exceed `Int`.
        let speed = min(max(CoursewareValue.double(payload["speed"]) ?? 1, 0), Double(delays.count - 1))
        return .typewriter(CoursewareTypewriter(
            text: CoursewareValue.plain(payload["text"]),
            font: CoursewareTypewriter.Font(rawValue: (payload["font"] as? String) ?? "") ?? .standard,
            scale: CoursewareTypewriter.scales[(payload["size"] as? String) ?? ""] ?? 1,
            characterDelay: delays[Int(speed)]
        ))
    }

    private static func code(_ payload: [String: Any], _: Context) -> CoursewareBlockContent {
        let content = CoursewareValue.string(payload["content"]) ?? ""
        return .code(
            content: String(content.prefix(self.maxFieldLength)),
            language: String(CoursewareValue.plain(payload["lang"]).prefix(40))
        )
    }

    /// `timestamp` is in milliseconds; a value small enough to be seconds
    /// is read as seconds.
    private static func date(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        guard let raw = CoursewareValue.double(payload["timestamp"]), raw > 0 else { return context.fallback() }
        let seconds = raw >= 100_000_000_000 ? raw / 1_000 : raw
        let style = CoursewareDateStyle(rawValue: (payload["style"] as? String) ?? "") ?? .date
        return .date(Date(timeIntervalSince1970: seconds), style: style)
    }

    private static func timeline(_ payload: [String: Any], _: Context) -> CoursewareBlockContent {
        let items = (payload["items"] as? [[String: Any]] ?? []).map { item in
            CoursewareTimelineItem(
                date: String(CoursewareValue.plain(item["date"]).prefix(32)),
                time: String(CoursewareValue.plain(item["time"]).prefix(16)),
                title: CoursewareValue.plain(item["title"]),
                description: CoursewareValue.plain(item["description"]),
                color: Self.paletteColor(item["color"]) ?? CoursewarePalette.studipBlue,
                icon: Self.icon(item["icon"])
            )
        }
        let key: (CoursewareTimelineItem) -> String = { "\($0.date) \($0.time)" }
        let sorted: [CoursewareTimelineItem] = switch (payload["sort"] as? String)?.lowercased() {
        case "asc": items.sorted { key($0) < key($1) }
        case "desc": items.sorted { key($0) > key($1) }
        default: items
        }
        let format = CoursewareTimeline.DateFormat(rawValue: (payload["dateformat"] as? String) ?? "") ?? .date
        return .timeline(CoursewareTimeline(dateFormat: format, items: sorted))
    }

    // MARK: - Links

    private static func link(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        let title = Self.first(CoursewareValue.plain(payload["title"]), context.title)
        guard (payload["type"] as? String) == "internal" else {
            return .link(Self.externalLink(payload["url"], title: title))
        }
        guard let target = CoursewareValue.string(payload["target"]), CoursewareIds.isValidNumeric(target) else {
            return context.fallback()
        }
        return .internalLink(title: title, targetId: target)
    }

    private static func embed(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        let title = Self.first(CoursewareValue.plain(payload["title"]), context.title)
        let provider = String(CoursewareValue.plain(payload["source"]).prefix(40))
        return .link(Self.externalLink(payload["url"], title: title, provider: provider))
    }

    /// With `submit_user_id` the web sends the person's id to the frame, so
    /// the app never opens that address itself.
    private static func iframe(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        if CoursewareValue.bool(payload["submit_user_id"]) == true { return context.fallback() }
        let title = Self.first(CoursewareValue.plain(payload["title"]), context.title)
        return .link(Self.externalLink(payload["url"], title: title))
    }

    /// Opens only after ``ExternalLinkSanitizer/isSafe(_:)``; anything else
    /// stays text.
    static func externalLink(_ raw: Any?, title: String, provider: String = "") -> CoursewareExternalLink {
        let address = String((CoursewareValue.string(raw) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(2_048))
        let url = URL(string: address).flatMap { ExternalLinkSanitizer.isSafe($0) ? $0 : nil }
        let display = url?.host ?? String(address.prefix(200))
        return CoursewareExternalLink(
            title: title.isEmpty ? display : title,
            url: url,
            displayText: display,
            provider: provider
        )
    }

    // MARK: - Files and media

    /// `downloadable: "false"` goes to the web: QuickLook always offers
    /// share and save.
    private static func document(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        guard CoursewareValue.bool(payload["downloadable"]) != false,
              let fileId = Self.fileId(payload["file_id"])
        else { return context.fallback() }
        return .file(CoursewareFileBlock(
            title: Self.first(CoursewareValue.plain(payload["title"]), context.title),
            fileId: fileId
        ))
    }

    private static func download(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        guard let fileId = Self.fileId(payload["file_id"]) else { return context.fallback() }
        return .file(CoursewareFileBlock(
            title: Self.first(CoursewareValue.plain(payload["title"]), context.title),
            info: CoursewareValue.plain(payload["info"]),
            fileId: fileId
        ))
    }

    private static func audio(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        self.media(payload, context, kind: .audio, fileSource: "studip_file")
    }

    private static func video(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        self.media(payload, context, kind: .video, fileSource: "studip")
    }

    /// A Stud.IP file plays natively, a web source is only a link, anything
    /// else (an audio folder as playlist) goes to the web.
    private static func media(
        _ payload: [String: Any],
        _ context: Context,
        kind: CoursewareMediaBlock.Kind,
        fileSource: String
    ) -> CoursewareBlockContent {
        let title = Self.first(CoursewareValue.plain(payload["title"]), context.title)
        switch payload["source"] as? String {
        case fileSource:
            guard let fileId = Self.fileId(payload["file_id"]) else { return context.fallback() }
            return .media(CoursewareMediaBlock(kind: kind, title: title, fileId: fileId))
        case "web":
            return .link(Self.externalLink(payload["web_url"], title: title))
        default:
            return context.fallback()
        }
    }

    /// Homework folders take submissions, which only the web offers.
    private static func folder(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        let folderType = (payload["folder-type"] as? String) ?? ""
        guard folderType != "HomeworkFolder" else { return context.fallback() }
        let files = (payload["files"] as? [[String: Any]] ?? []).compactMap { raw -> CoursewareFolderFile? in
            guard let id = Self.fileId(raw["id"]) else { return nil }
            let attributes = raw["attributes"] as? [String: Any] ?? raw
            return CoursewareFolderFile(
                id: id,
                name: PathSanitizer.sanitizeName(CoursewareValue.plain(attributes["name"])),
                mimeType: String(CoursewareValue.plain(attributes["mime-type"]).prefix(100)),
                filesize: max(0, CoursewareValue.int64(attributes["filesize"]) ?? 0)
            )
        }
        return .folder(title: Self.first(CoursewareValue.plain(payload["title"]), context.title), files: files)
    }

    private static func blubber(_ payload: [String: Any], _ context: Context) -> CoursewareBlockContent {
        guard let id = fileId(payload["thread_id"]) else { return context.fallback() }
        return .blubber(threadId: id)
    }

    // MARK: - Helpers

    /// A 32-hex id (file refs, Blubber threads) or `nil`.
    private static func fileId(_ raw: Any?) -> String? {
        guard let id = CoursewareValue.string(raw), CoursewareIds.isValidFileId(id) else { return nil }
        return id
    }

    /// A hex colour value or `nil`.
    private static func hex(_ raw: Any?) -> String? {
        CoursewareValue.string(raw).flatMap { CoursewarePalette.hex($0) }
    }

    /// A palette class name (or a hex value) as `#rrggbb`, or `nil`.
    private static func paletteColor(_ raw: Any?) -> String? {
        guard let value = CoursewareValue.string(raw) else { return nil }
        return CoursewarePalette.hex(named: value) ?? CoursewarePalette.hex(value)
    }

    /// A Stud.IP icon name: letters, digits, `-` and `_` only.
    private static func icon(_ raw: Any?) -> String {
        let name = CoursewareValue.plain(raw).trimmingCharacters(in: .whitespaces)
        let allowed = name.count <= 60 && name.unicodeScalars.allSatisfy {
            ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "-" || $0 == "_"
        }
        return allowed ? name : ""
    }

    private static func first(_ preferred: String, _ fallback: String) -> String {
        preferred.isEmpty ? fallback : preferred
    }
}
