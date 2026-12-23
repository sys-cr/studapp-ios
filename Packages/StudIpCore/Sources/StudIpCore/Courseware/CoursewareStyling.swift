//
//  CoursewareStyling.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  How authors style the blocks that carry their own design: the eye
//  catcher (`headline`), the key point, the timeline and the typewriter.
//  Values follow the block types' `initialPayload()` and the colour table
//  of Stud.IP's Courseware (`mixins/courseware/colors.js`). Colours leave
//  here only as `#rrggbb`; anything else falls back to the block's
//  default, so the views never parse CSS.
//

import Foundation

/// The colours of Stud.IP's Courseware, by class name.
public enum CoursewarePalette {
    /// Blue of Stud.IP, the default of most blocks.
    public static let studipBlue = "#28497c"

    /// Class name → hex, as in the web's colour picker.
    static let colors: [String: String] = [
        "black": "#000000",
        "white": "#ffffff",
        "studip-blue": "#28497c",
        "studip-lightblue": "#e7ebf1",
        "studip-red": "#d60000",
        "studip-green": "#008512",
        "studip-yellow": "#ffbd33",
        "studip-gray": "#636a71",
        "charcoal": "#3c454e",
        "royal-purple": "#8656a2",
        "iguana-green": "#66b570",
        "queen-blue": "#536d96",
        "verdigris": "#41afaa",
        "mulberry": "#bf5796",
        "pumpkin": "#f26e00",
        "sunglow": "#ffca5c",
        "apple-green": "#8bbd40"
    ]

    /// Names of older Courseware versions, still stored in many blocks.
    static let legacyNames: [String: String] = [
        "blue": "studip-blue",
        "lightblue": "studip-lightblue",
        "red": "studip-red",
        "green": "studip-green",
        "yellow": "studip-yellow",
        "grey": "studip-gray",
        "gray": "studip-gray",
        "studip-grey": "studip-gray"
    ]

    /// The hex value of a class name, or `nil` for an unknown one.
    public static func hex(named name: String) -> String? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        return self.colors[key] ?? self.legacyNames[key].flatMap { self.colors[$0] }
    }

    /// `value` as lower-case `#rrggbb` when it is a hex colour (`#rgb` is
    /// expanded), otherwise `nil`.
    public static func hex(_ value: String) -> String? {
        var hex = value.trimmingCharacters(in: .whitespaces).lowercased()
        guard hex.hasPrefix("#") else { return nil }
        hex.removeFirst()
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + hex
    }
}

// MARK: - Eye catcher

/// A `headline` block: title on a coloured, gradient or picture background.
public struct CoursewareHeadline: Hashable, Sendable {
    /// Layout of title, subtitles and icon.
    public enum Style: String, Hashable, Sendable {
        /// Very large title.
        case heavy
        /// Title on a translucent band.
        case ribbon
        /// Title on a solid band at the side.
        case vertical
        /// Large icon above the title.
        case bigIconTop = "bigicon_top"
        /// Large icon before the title, no subtitle.
        case bigIconBefore = "bigicon_before"
        /// Icon above, lines above and below the title.
        case iconTopLines = "icon_top_lines"
        /// Slanted capitals with a second subtitle.
        case skewText = "skew_text"
    }

    /// How much room the block takes.
    public enum Height: String, Hashable, Sendable {
        case full
        case half
        case quarter
    }

    /// What lies behind the text.
    public enum Background: Hashable, Sendable {
        /// A solid colour (`#rrggbb`).
        case color(String)
        /// One of Courseware's named gradients (`color-blue`, `paper`, …).
        case gradient(String)
        /// A picture from Stud.IP's file store; `fallback` is shown until it
        /// has loaded and when it cannot be shown.
        case image(fileId: String, fallback: String)
    }

    public let title: String
    public let subtitle: String
    public let secondSubtitle: String
    public let style: Style
    public let height: Height
    public let background: Background
    /// Text colour (`#rrggbb`).
    public let textColor: String
    /// Band colour of `ribbon` and `vertical` (`#rrggbb`).
    public let textBackgroundColor: String
    /// Stud.IP icon name; empty without one.
    public let icon: String

    /// Creates an eye catcher.
    public init(
        title: String,
        subtitle: String = "",
        secondSubtitle: String = "",
        style: Style = .bigIconBefore,
        height: Height = .half,
        background: Background = .color(CoursewarePalette.studipBlue),
        textColor: String = "#ffffff",
        textBackgroundColor: String = "#000000",
        icon: String = ""
    ) {
        self.title = title
        self.subtitle = subtitle
        self.secondSubtitle = secondSubtitle
        self.style = style
        self.height = height
        self.background = background
        self.textColor = textColor
        self.textBackgroundColor = textBackgroundColor
        self.icon = icon
    }

    /// Whether the style shows the icon.
    public var showsIcon: Bool {
        [.bigIconTop, .bigIconBefore, .iconTopLines].contains(self.style) && self.icon.isEmpty == false
    }

    /// Whether the style shows the subtitle.
    public var showsSubtitle: Bool {
        self.style != .bigIconBefore && self.subtitle.isEmpty == false
    }

    /// Whether the style shows the second subtitle.
    public var showsSecondSubtitle: Bool {
        self.style == .skewText && self.secondSubtitle.isEmpty == false
    }
}

// MARK: - Key point

/// A `key-point` block: one sentence with an icon in a colour.
public struct CoursewareKeyPoint: Hashable, Sendable {
    public let text: String
    /// Stud.IP icon name; empty without one.
    public let icon: String
    /// Accent colour (`#rrggbb`).
    public let color: String

    /// Creates a key point.
    public init(text: String, icon: String = "", color: String = CoursewarePalette.studipBlue) {
        self.text = text
        self.icon = icon
        self.color = color
    }
}

// MARK: - Timeline

/// A `timeline` block.
public struct CoursewareTimeline: Hashable, Sendable {
    /// What each entry's heading shows.
    public enum DateFormat: String, Hashable, Sendable {
        case year
        case date
        case time
        case datetime
        /// The heading shows the title instead.
        case none
    }

    public let dateFormat: DateFormat
    /// Entries in the order the author chose.
    public let items: [CoursewareTimelineItem]

    /// Creates a timeline.
    public init(dateFormat: DateFormat = .date, items: [CoursewareTimelineItem]) {
        self.dateFormat = dateFormat
        self.items = items
    }
}

/// One entry of a `timeline` block, plain text only.
public struct CoursewareTimelineItem: Hashable, Sendable {
    /// Raw `date` (`yyyy-MM-dd`) as the editor stored it.
    public let date: String
    /// Raw `time` (`HH:mm`), may be empty.
    public let time: String
    public let title: String
    public let description: String
    /// Accent colour (`#rrggbb`).
    public let color: String
    /// Stud.IP icon name; empty without one.
    public let icon: String

    /// Creates a timeline entry.
    public init(
        date: String,
        time: String,
        title: String,
        description: String,
        color: String = CoursewarePalette.studipBlue,
        icon: String = ""
    ) {
        self.date = date
        self.time = time
        self.title = title
        self.description = description
        self.color = color
        self.icon = icon
    }
}

// MARK: - Typewriter

/// A `typewriter` block: text that types itself.
public struct CoursewareTypewriter: Hashable, Sendable {
    /// Typeface the author picked.
    public enum Font: String, Hashable, Sendable {
        case standard = "font-default"
        case typewriter = "font-typewriter"
        case trebuchet = "font-trebuchet"
        case tahoma = "font-tahoma"
        case georgia = "font-georgia"
        case narrow = "font-narrow"
    }

    /// Delay per character for the speeds slow, normal, fast, very fast.
    static let delays = [200, 100, 50, 25]
    /// Text sizes for `size-default`, `size-tall`, `size-grande`, `size-huge`.
    static let scales = ["size-default": 1.0, "size-tall": 1.25, "size-grande": 1.5, "size-huge": 2.0]

    public let text: String
    public let font: Font
    /// Multiple of the body text size.
    public let scale: Double
    /// Milliseconds between two characters.
    public let characterDelay: Int

    /// Creates a typewriter block.
    public init(text: String, font: Font = .standard, scale: Double = 1, characterDelay: Int = 100) {
        self.text = text
        self.font = font
        self.scale = scale
        self.characterDelay = characterDelay
    }
}
