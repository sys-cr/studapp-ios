//
//  CoursewareModels.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Read-only domain of the Stud.IP Courseware: units, the page
//  tree, a page with its sections and blocks. Everything here lives in
//  memory only – nothing is persisted.
//

import Foundation

/// One learning unit of a course (`courseware-units`) with its root page.
public struct CoursewareUnit: Hashable, Sendable, Identifiable {
    /// Unit id (`^[0-9]{1,18}$`).
    public let id: String
    /// Server `position`; the instance does not sort, the app does.
    public let position: Int
    /// Id of the unit's root page.
    public let rootElementId: String
    /// Title of the root page.
    public let title: String
    /// `payload.description` of the root page as plain text, shortened.
    public let description: String
    /// `config.sequential_progression`: pages unlock one after another,
    /// and only the web records the progress.
    public let isSequential: Bool
    /// `can-visit` of the root page.
    public let rootCanVisit: Bool

    /// Creates a unit.
    public init(
        id: String,
        position: Int,
        rootElementId: String,
        title: String,
        description: String = "",
        isSequential: Bool = false,
        rootCanVisit: Bool = true
    ) {
        self.id = id
        self.position = position
        self.rootElementId = rootElementId
        self.title = title
        self.description = description
        self.isSequential = isSequential
        self.rootCanVisit = rootCanVisit
    }
}

/// What a page is for (`purpose`). Only `task` changes the behaviour.
public enum CoursewarePurpose: String, Hashable, Sendable {
    case content
    case task
    case other

    init(raw: String?) {
        self = raw.flatMap(Self.init(rawValue:)) ?? .other
    }
}

/// One page of the tree, as `descendants` describes it – no content.
public struct CoursewareNode: Hashable, Sendable, Identifiable {
    /// Page id (`^[0-9]{1,18}$`).
    public let id: String
    /// Id of the parent page; `nil` for the root.
    public let parentId: String?
    /// Page title.
    public let title: String
    /// Server `position` among its siblings.
    public let position: Int
    /// `purpose`; `task` pages open in the web.
    public let purpose: CoursewarePurpose
    /// `can-visit`; `false` pages are shown locked and never loaded.
    public let canVisit: Bool
    /// `is-link`: a page that mirrors another one.
    public let isLink: Bool

    /// Creates a node.
    public init(
        id: String,
        parentId: String?,
        title: String,
        position: Int,
        purpose: CoursewarePurpose = .content,
        canVisit: Bool = true,
        isLink: Bool = false
    ) {
        self.id = id
        self.parentId = parentId
        self.title = title
        self.position = position
        self.purpose = purpose
        self.canVisit = canVisit
        self.isLink = isLink
    }

    /// Opens in the app: visitable and not a task.
    public var isReadable: Bool {
        self.canVisit && self.purpose != .task
    }
}

/// How a section groups its blocks (`container-type`).
public enum CoursewareContainerKind: String, Hashable, Sendable {
    case list
    case accordion
    case tabs
}

/// A section of a page (`courseware-containers`), its groups in order.
public struct CoursewareContainer: Hashable, Sendable, Identifiable {
    /// How much of the page's width the section takes (`payload.colspan`).
    public enum Width: String, Hashable, Sendable {
        case full
        /// Half the width; two in a row sit side by side.
        case half
        /// Half the width, centred.
        case halfCenter = "half-center"
    }

    public let id: String
    public let kind: CoursewareContainerKind
    public let sections: [CoursewareSection]
    public let width: Width

    /// Creates a container.
    public init(id: String, kind: CoursewareContainerKind, sections: [CoursewareSection], width: Width = .full) {
        self.id = id
        self.kind = kind
        self.sections = sections
        self.width = width
    }

    /// Containers in rows as a wide screen lays them out: two consecutive
    /// half-width containers share a row, every other container has its own.
    public static func rows(_ containers: [CoursewareContainer]) -> [[CoursewareContainer]] {
        var rows: [[CoursewareContainer]] = []
        for container in containers {
            if container.width == .half, let last = rows.last, last.count == 1, last[0].width == .half {
                rows[rows.count - 1].append(container)
            } else {
                rows.append([container])
            }
        }
        return rows
    }
}

/// One group of a container (`payload.sections[]`): a name and its blocks.
public struct CoursewareSection: Hashable, Sendable {
    /// Group name; empty for plain lists.
    public let name: String
    public let blocks: [CoursewareBlock]

    /// Creates a section.
    public init(name: String, blocks: [CoursewareBlock]) {
        self.name = name
        self.blocks = blocks
    }
}

/// A block of a page, decoded into what the app shows for it.
public struct CoursewareBlock: Hashable, Sendable, Identifiable {
    /// Block id (`^[0-9]{1,18}$`).
    public let id: String
    /// Server `block-type`; only ever logged, never shown raw to VoiceOver
    /// without a translation.
    public let type: String
    /// Block title as the editor named it (`Text`, `Video`, …).
    public let title: String
    public let content: CoursewareBlockContent

    /// Creates a block.
    public init(id: String, type: String, title: String, content: CoursewareBlockContent) {
        self.id = id
        self.type = type
        self.title = title
        self.content = content
    }
}

/// What the app renders for a block. Everything without a native view is
/// ``fallback(_:)``: a row that opens the page in the web.
public enum CoursewareBlockContent: Hashable, Sendable {
    case text(CoursewareRichText)
    case headline(CoursewareHeadline)
    case link(CoursewareExternalLink)
    case internalLink(title: String, targetId: String)
    case file(CoursewareFileBlock)
    case media(CoursewareMediaBlock)
    case keyPoint(CoursewareKeyPoint)
    case code(content: String, language: String)
    case date(Date, style: CoursewareDateStyle)
    case typewriter(CoursewareTypewriter)
    case tableOfContents(title: String)
    case timeline(CoursewareTimeline)
    case folder(title: String, files: [CoursewareFolderFile])
    case blubber(threadId: String)
    /// A `confirm` block: its statement, plain text. Confirming writes the
    /// person's progress, which the app does not record, so it happens on
    /// the web.
    case confirm(text: String)
    case chart(CoursewareChart)
    case gallery(CoursewareGallery)
    case dialogCards([CoursewareDialogCard])
    case comparison(CoursewareComparison)
    case imageMap(CoursewareImageMap)
    case canvas(CoursewareCanvas)
    case fallback(CoursewareFallback)
}

/// An external target the person opens herself. `url` is set only when it
/// passes ``ExternalLinkSanitizer/isSafe(_:)``; otherwise the address is
/// shown as text.
public struct CoursewareExternalLink: Hashable, Sendable {
    public let title: String
    /// Safe target, or `nil` (then shown as text only).
    public let url: URL?
    /// Host or raw address for display.
    public let displayText: String
    /// Provider of an embed (`youtube`, …); empty otherwise.
    public let provider: String

    /// Creates a link.
    public init(title: String, url: URL?, displayText: String, provider: String = "") {
        self.title = title
        self.url = url
        self.displayText = displayText
        self.provider = provider
    }
}

/// A Stud.IP file a `document` or `download` block points at.
public struct CoursewareFileBlock: Hashable, Sendable {
    public let title: String
    /// Plain-text note (`download.info`).
    public let info: String
    /// File-ref id (`^[0-9a-f]{32}$`).
    public let fileId: String

    /// Creates a file block.
    public init(title: String, info: String = "", fileId: String) {
        self.title = title
        self.info = info
        self.fileId = fileId
    }
}

/// Audio or video from a Stud.IP file, played from the local copy.
public struct CoursewareMediaBlock: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case audio
        case video
    }

    public let kind: Kind
    public let title: String
    /// File-ref id (`^[0-9a-f]{32}$`).
    public let fileId: String

    /// Creates a media block.
    public init(kind: Kind, title: String, fileId: String) {
        self.kind = kind
        self.title = title
        self.fileId = fileId
    }
}

/// `date` block style.
public enum CoursewareDateStyle: String, Hashable, Sendable {
    /// Shown as a static relative time ("in 3 days"), no animation.
    case countdown
    case date
}

/// A file listed by a `folder` block.
public struct CoursewareFolderFile: Hashable, Sendable, Identifiable {
    /// File-ref id (`^[0-9a-f]{32}$`).
    public let id: String
    public let name: String
    public let mimeType: String
    public let filesize: Int64

    /// Creates a folder entry.
    public init(id: String, name: String, mimeType: String, filesize: Int64) {
        self.id = id
        self.name = name
        self.mimeType = mimeType
        self.filesize = filesize
    }
}

/// A block the app does not render natively; the row opens the page in
/// the web.
public struct CoursewareFallback: Hashable, Sendable {
    /// Why there is no native view.
    public enum Reason: Hashable, Sendable {
        /// Block type without a native view (plugin types, `error`, …).
        case unsupportedType
        /// Native type, but this payload needs the web (download blocked,
        /// user id sent to the iframe, homework folder, invalid id, …).
        case needsWeb
        /// The confirm action of a `confirm` block, which is a write and
        /// stays on the web; the statement itself is shown natively.
        case confirm
        /// The page holds more blocks than the app shows.
        case moreContent
    }

    public let reason: Reason
    /// Server `block-type`.
    public let blockType: String
    /// Text shown with the row, plain; empty for most reasons.
    public let text: String

    /// Creates a fallback.
    public init(reason: Reason, blockType: String, text: String = "") {
        self.reason = reason
        self.blockType = blockType
        self.text = text
    }
}

/// A page with its content, as one request returns it.
public struct CoursewarePage: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    /// `can-visit` as the page itself reports it.
    public let canVisit: Bool
    public let purpose: CoursewarePurpose
    public let isLink: Bool
    /// Sections in `position` order, without blocks hidden by `visible`.
    public let containers: [CoursewareContainer]
    /// Blocks beyond ``CoursewareLimits/maxBlocksPerPage``; shown as one
    /// fallback row.
    public let omittedBlockCount: Int

    /// Creates a page.
    public init(
        id: String,
        title: String,
        canVisit: Bool = true,
        purpose: CoursewarePurpose = .content,
        isLink: Bool = false,
        containers: [CoursewareContainer],
        omittedBlockCount: Int = 0
    ) {
        self.id = id
        self.title = title
        self.canVisit = canVisit
        self.purpose = purpose
        self.isLink = isLink
        self.containers = containers
        self.omittedBlockCount = omittedBlockCount
    }

    /// `true` when the page shows no block at all.
    public var isEmpty: Bool {
        self.omittedBlockCount == 0 && self.containers.allSatisfy { container in
            container.sections.allSatisfy(\.blocks.isEmpty)
        }
    }
}
