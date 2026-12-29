//
//  CoursewareInteractive.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The blocks that show pictures or data in their own way: chart,
//  gallery, dialog cards, before/after comparison, image map and the
//  canvas's background. Values follow the block types' payloads (see
//  `getPayload()` of Gallery and DialogCards, which add the folder's
//  files and the cards' files). Pictures are file refs of the instance;
//  anything on another server stays a link and is never loaded.
//

#if canImport(CoreGraphics)
    import CoreGraphics
#endif
import Foundation

// MARK: - Chart

/// A `chart` block.
public struct CoursewareChart: Hashable, Sendable {
    /// How the values are drawn.
    public enum Kind: String, Hashable, Sendable {
        case bar
        case horizontalBar
        case line
        case pie
        case doughnut
        case polarArea
    }

    /// One value with its label and colour.
    public struct Entry: Hashable, Sendable {
        public let label: String
        public let value: Double
        /// `#rrggbb` from the chart's own colour table.
        public let color: String

        /// Creates an entry.
        public init(label: String, value: Double, color: String) {
            self.label = label
            self.value = value
            self.color = color
        }
    }

    /// The chart block's colour table (`CoursewareChartBlock.vue`).
    static let colors: [String: String] = [
        "red": "#c0392b",
        "blue": "#3498db",
        "yellow": "#f1c40f",
        "green": "#2ecc71",
        "purple": "#9b59b6",
        "orange": "#e67e22",
        "turquoise": "#1abc9c",
        "grey": "#34495e",
        "lightgrey": "#95a5a6",
        "black": "#000000"
    ]

    /// Most entries kept from a payload.
    static let maxEntries = 100

    public let title: String
    public let kind: Kind
    public let entries: [Entry]

    /// Creates a chart.
    public init(title: String, kind: Kind, entries: [Entry]) {
        self.title = title
        self.kind = kind
        self.entries = entries
    }
}

// MARK: - Gallery

/// A `gallery` block: the pictures of a folder.
public struct CoursewareGallery: Hashable, Sendable {
    public enum Layout: String, Hashable, Sendable {
        case carousel
        case grid
    }

    /// One picture.
    public struct Picture: Hashable, Sendable, Identifiable {
        /// File-ref id (`^[0-9a-f]{32}$`).
        public let id: String
        public let name: String
        public let description: String

        /// Creates a picture.
        public init(id: String, name: String, description: String = "") {
            self.id = id
            self.name = name
            self.description = description
        }
    }

    public let layout: Layout
    public let pictures: [Picture]
    public let showsNames: Bool
    public let showsDescriptions: Bool

    /// Creates a gallery.
    public init(layout: Layout, pictures: [Picture], showsNames: Bool = false, showsDescriptions: Bool = false) {
        self.layout = layout
        self.pictures = pictures
        self.showsNames = showsNames
        self.showsDescriptions = showsDescriptions
    }
}

// MARK: - Dialog cards

/// A `dialog-cards` block: cards to turn over.
public struct CoursewareDialogCard: Hashable, Sendable, Identifiable {
    public let id: Int
    public let frontText: String
    /// File-ref id of the front picture, or `nil`.
    public let frontImage: String?
    public let backText: String
    /// File-ref id of the back picture, or `nil`.
    public let backImage: String?

    /// Creates a card.
    public init(id: Int, frontText: String, frontImage: String? = nil, backText: String, backImage: String? = nil) {
        self.id = id
        self.frontText = frontText
        self.frontImage = frontImage
        self.backText = backText
        self.backImage = backImage
    }
}

// MARK: - Before / after

/// A `before-after` block with both pictures in Stud.IP's file store.
public struct CoursewareComparison: Hashable, Sendable {
    /// File-ref id of the picture before.
    public let before: String
    /// File-ref id of the picture after.
    public let after: String

    /// Creates a comparison.
    public init(before: String, after: String) {
        self.before = before
        self.after = after
    }
}

// MARK: - Image map

/// An `image-map` block: a picture with areas that lead somewhere.
public struct CoursewareImageMap: Hashable, Sendable {
    /// Width the editor lays the picture out at; shapes use this space.
    public static let canvasWidth = 1_085.0

    /// Where an area leads.
    public enum Target: Hashable, Sendable {
        /// A safe https address.
        case external(URL)
        /// A page of the same unit (numeric id).
        case page(String)
        /// Nowhere the app can open.
        case none
    }

    /// The outline of an area, in the editor's canvas space.
    public enum Outline: Hashable, Sendable {
        case rect(x: Double, y: Double, width: Double, height: Double)
        case circle(centerX: Double, centerY: Double, radius: Double)
        case ellipse(centerX: Double, centerY: Double, radiusX: Double, radiusY: Double)

        /// The bounding box in the editor's canvas space.
        public var frame: CGRect {
            switch self {
            case let .rect(x, y, width, height):
                CGRect(x: x, y: y, width: width, height: height)
            case let .circle(centerX, centerY, radius):
                CGRect(x: centerX - radius, y: centerY - radius, width: 2 * radius, height: 2 * radius)
            case let .ellipse(centerX, centerY, radiusX, radiusY):
                CGRect(x: centerX - radiusX, y: centerY - radiusY, width: 2 * radiusX, height: 2 * radiusY)
            }
        }
    }

    /// One area.
    public struct Area: Hashable, Sendable {
        public let outline: Outline
        /// Fill as `#rrggbb`, or `nil` for transparent.
        public let fill: String?
        /// Text inside the area; empty without one.
        public let text: String
        /// Text colour (`#rrggbb`).
        public let textColor: String
        /// Name of the area (the link's title).
        public let title: String
        public let target: Target

        /// Creates an area.
        public init(outline: Outline, fill: String?, text: String, textColor: String, title: String, target: Target) {
            self.outline = outline
            self.fill = fill
            self.text = text
            self.textColor = textColor
            self.title = title
            self.target = target
        }
    }

    /// The image map's colour table (`CoursewareImageMapBlock.vue`).
    static let colors: [String: String] = [
        "white": "#ffffff",
        "blue": "#3498db",
        "green": "#2ecc71",
        "purple": "#9b59b6",
        "red": "#e74c3c",
        "yellow": "#fed330",
        "orange": "#f39c12",
        "grey": "#ecf0f1",
        "darkgrey": "#34495e",
        "black": "#000000"
    ]

    /// Fills on which the web writes white text.
    static let darkFills: Set<String> = ["black", "darkgrey", "purple"]

    /// Most areas kept from a payload.
    static let maxAreas = 200

    /// File-ref id of the picture.
    public let image: String
    public let areas: [Area]

    /// Creates an image map.
    public init(image: String, areas: [Area]) {
        self.image = image
        self.areas = areas
    }
}

// MARK: - Canvas

/// A `canvas` block: drawing happens in the web; the app shows the background.
public struct CoursewareCanvas: Hashable, Sendable {
    public let title: String
    /// File-ref id of the background picture, or `nil`.
    public let image: String?

    /// Creates a canvas.
    public init(title: String, image: String?) {
        self.title = title
        self.image = image
    }
}
