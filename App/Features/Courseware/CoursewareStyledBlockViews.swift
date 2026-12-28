//
//  CoursewareStyledBlockViews.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The blocks that carry their author's design: eye catcher, key point,
//  timeline and typewriter, drawn natively after the web's layout and
//  scaled to a phone. Icons are Stud.IP's own (asset catalog
//  `StudipIcons`). Colours stay as set on surfaces the author coloured;
//  accents on the page are made readable in dark mode.
//

import StudIpCore
import StudIpUI
import SwiftUI

// MARK: - Icons

/// One of Stud.IP's icons, tinted like text; an unknown name shows a generic shape.
struct StudipIcon: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Group {
            if UIImage(named: "StudipIcons/\(self.name)") != nil {
                Image("StudipIcons/\(self.name)").resizable().renderingMode(.template)
            } else {
                Image(systemName: "square.dashed").resizable()
            }
        }
        .scaledToFit()
        .frame(width: self.size, height: self.size)
        .accessibilityHidden(true)
    }
}

// MARK: - Eye catcher

struct CoursewareHeadlineView: View {
    let headline: CoursewareHeadline
    let loader: (any CoursewareImageLoading)?

    @Environment(\.displayScale) private var displayScale
    @State private var picture: CGImage?

    private var minHeight: CGFloat {
        switch self.headline.height {
        case .full: 320
        case .half: 200
        case .quarter: 112
        }
    }

    private var isSmall: Bool {
        self.headline.height == .quarter
    }

    private var textColor: Color {
        Color(hexString: self.headline.textColor) ?? .white
    }

    var body: some View {
        self.content
            .padding(Spacing.l)
            .frame(maxWidth: .infinity, minHeight: self.minHeight)
            .background { self.background }
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .task(id: self.imageId) { await self.loadPicture() }
    }

    @ViewBuilder
    private var content: some View {
        switch self.headline.style {
        case .bigIconBefore:
            HStack(spacing: Spacing.l) {
                self.icon(size: self.isSmall ? 48 : 88)
                self.title(alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        case .bigIconTop:
            VStack(spacing: Spacing.m) {
                self.icon(size: self.isSmall ? 40 : 80)
                self.titles(alignment: .center)
            }
        case .iconTopLines:
            VStack(spacing: Spacing.m) {
                self.icon(size: self.isSmall ? 32 : 56)
                self.line
                self.titles(alignment: .center)
                self.line
            }
        case .ribbon:
            self.titles(alignment: .center)
                .padding(Spacing.m)
                .frame(maxWidth: .infinity)
                .background(self.band.opacity(0.5))
        case .vertical:
            HStack(alignment: .top, spacing: Spacing.m) {
                Text(verbatim: self.headline.title.uppercased())
                    .font(StudAppFont.lato(size: self.isSmall ? 17 : 24, weight: .bold))
                    .foregroundStyle(self.textColor)
                    .padding(Spacing.m)
                    .background(self.band)
                if self.headline.showsSubtitle {
                    self.subtitle(self.headline.subtitle).padding(Spacing.s).background(self.band.opacity(0.5))
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        case .heavy:
            self.titles(alignment: .center, size: self.isSmall ? 40 : 64)
        case .skewText:
            VStack(alignment: .leading, spacing: 0) {
                self.titles(alignment: .leading, size: self.isSmall ? 28 : 44, uppercase: true)
            }
            .rotationEffect(.degrees(-8))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var band: Color {
        Color(hexString: self.headline.textBackgroundColor) ?? .black
    }

    private var line: some View {
        Rectangle().fill(self.textColor).frame(height: 4).accessibilityHidden(true)
    }

    @ViewBuilder
    private func icon(size: CGFloat) -> some View {
        if self.headline.showsIcon {
            StudipIcon(name: self.headline.icon, size: size).foregroundStyle(self.textColor)
        }
    }

    private func titles(alignment: HorizontalAlignment, size: CGFloat? = nil, uppercase: Bool = false) -> some View {
        VStack(alignment: alignment, spacing: Spacing.xs) {
            self.title(alignment: alignment, size: size, uppercase: uppercase)
            if self.headline.showsSubtitle { self.subtitle(self.headline.subtitle, uppercase: uppercase) }
            if self.headline.showsSecondSubtitle { self.subtitle(self.headline.secondSubtitle, uppercase: uppercase) }
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }

    private func title(alignment: HorizontalAlignment, size: CGFloat? = nil, uppercase: Bool = false) -> some View {
        StudAppHyphenatedText(
            uppercase ? self.headline.title.uppercased() : self.headline.title,
            size: size ?? (self.isSmall ? 26 : 36),
            weight: .bold,
            relativeTo: .largeTitle,
            alignment: alignment == .center ? .center : .leading
        )
        .foregroundStyle(self.textColor)
    }

    private func subtitle(_ text: String, uppercase: Bool = false) -> some View {
        StudAppHyphenatedText(
            uppercase ? text.uppercased() : text,
            size: 17,
            weight: .bold,
            relativeTo: .headline,
            alignment: .center
        )
        .foregroundStyle(self.textColor)
    }

    // MARK: Background

    @ViewBuilder
    private var background: some View {
        switch self.headline.background {
        case let .color(hex):
            Color(hexString: hex) ?? .gray
        case let .gradient(name):
            CoursewareGradient.view(name)
        case let .image(_, fallback):
            if let picture {
                Image(decorative: picture, scale: self.displayScale).resizable().scaledToFill()
            } else {
                Color(hexString: fallback) ?? .gray
            }
        }
    }

    private var imageId: String? {
        if case let .image(fileId, _) = self.headline.background { fileId } else { nil }
    }

    private func loadPicture() async {
        guard let imageId, let loader else { return }
        let maxPixel = Int(440 * self.displayScale)
        self.picture = try? await loader.image(fileId: imageId, maxPixel: maxPixel).cgImage
    }
}

/// Courseware's named gradients for the eye catcher. The web layers several
/// blended gradients for some of them; these keep their colours and direction.
enum CoursewareGradient {
    struct Stops {
        let colors: [String]
        let start: UnitPoint
        let end: UnitPoint
    }

    static func view(_ name: String) -> some View {
        let stops = self.stops(name)
        return LinearGradient(
            colors: stops.colors.compactMap { Color(hexString: $0) },
            startPoint: stops.start,
            endPoint: stops.end
        )
    }

    static func stops(_ name: String) -> Stops {
        let across: (UnitPoint, UnitPoint) = (.leading, .trailing)
        let diagonal: (UnitPoint, UnitPoint) = (.topLeading, .bottomTrailing)
        let down: (UnitPoint, UnitPoint) = (.top, .bottom)
        let table: [String: ([String], (UnitPoint, UnitPoint))] = [
            "color-blue": (["#28497c", "#28497c", "#7e92b0"], across),
            "color-purple": (["#682c8b", "#682c8b", "#a480b9"], across),
            "color-violet": (["#af2d7b", "#af2d7b", "#cf81b0"], across),
            "color-red": (["#d60000", "#d60000", "#e76666"], across),
            "color-orange": (["#f26e00", "#f26e00", "#f7a866"], across),
            "color-yellow": (["#ffbd33", "#ffbd33", "#ffd785"], across),
            "color-green": (["#6ead10", "#6ead10", "#a8ce70"], across),
            "color-petrol": (["#129c94", "#129c94", "#70c3bf"], across),
            "color-grey": (["#3c454e", "#3c454e", "#898f94"], across),
            "blue-bar": (["#e7ebf1", "#d4dbe5", "#7e92b0", "#28497c"], diagonal),
            "green-bar": (["#c5dea0", "#8bbd40", "#129c94", "#66b570"], diagonal),
            "paper": (["#ffffff", "#f3f4f5"], down),
            "blueprint": (["#28497c", "#1f3f70"], down),
            "grid": (["#3c454e", "#000000"], down),
            "faded-sun": (["#cd6e8a", "#f5eab0", "#a2758d"], down),
            "romantic-sun": (["#ffb7b7", "#720066"], diagonal),
            "bright-rain": (["#00ff94", "#669600", "#720059"], diagonal),
            "soft-weather": (["#48dd9e", "#5a60e4", "#36008e"], diagonal)
        ]
        let entry = table[name] ?? table["color-blue"] ?? ([CoursewarePalette.studipBlue], across)
        return Stops(colors: entry.0, start: entry.1.0, end: entry.1.1)
    }
}

// MARK: - Key point

/// The sentence on a light tint of its colour, the icon in a ringed circle.
struct CoursewareKeyPointView: View {
    let keyPoint: CoursewareKeyPoint
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
        AuthorColor.onPage(self.keyPoint.color, dark: self.colorScheme == .dark)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            ZStack {
                Circle().fill(StudAppColor.background)
                Circle().strokeBorder(self.accent, lineWidth: 4)
                StudipIcon(name: self.keyPoint.icon.isEmpty ? "courseware" : self.keyPoint.icon, size: 28)
                    .foregroundStyle(self.accent)
            }
            .frame(width: 56, height: 56)
            Text(verbatim: self.keyPoint.text)
                .font(StudAppFont.title3)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Spacing.s)
        }
        .padding(Spacing.m)
        .background(
            self.accent.opacity(0.2),
            in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("feat.courseware.key_point.a11y_label \(self.keyPoint.text)"))
    }
}

// MARK: - Timeline

/// One column, as the web shows it on narrow screens: a line with ringed
/// icons, each entry a card whose heading carries the entry's colour.
struct CoursewareTimelineView: View {
    let timeline: CoursewareTimeline
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            ForEach(Array(self.timeline.items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: Spacing.m) {
                    let accent = AuthorColor.onPage(item.color, dark: self.colorScheme == .dark)
                    ZStack {
                        Circle().fill(StudAppColor.background)
                        Circle().strokeBorder(accent, lineWidth: 2)
                        StudipIcon(name: item.icon.isEmpty ? "courseware" : item.icon, size: 20)
                            .foregroundStyle(accent)
                    }
                    .frame(width: 40, height: 40)
                    self.card(item)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .background(alignment: .leading) {
            Rectangle()
                .fill(StudAppColor.textSecondary.opacity(0.4))
                .frame(width: 3)
                .padding(.leading, 18.5)
                .accessibilityHidden(true)
        }
    }

    private func card(_ item: CoursewareTimelineItem) -> some View {
        let surface = AuthorColor.surface(item.color)
        let heading = Self.heading(item, format: self.timeline.dateFormat)
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: heading.isEmpty ? " " : heading)
                .font(StudAppFont.headline)
                .foregroundStyle(surface.text)
                .padding(Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(surface.fill)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if self.timeline.dateFormat != .none, item.title.isEmpty == false {
                    Text(verbatim: item.title).font(StudAppFont.headline)
                }
                if item.description.isEmpty == false {
                    Text(verbatim: item.description).font(StudAppFont.subheadline)
                }
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(StudAppColor.backgroundSecondary)
        .clipShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
    }

    /// The heading as the web builds it from `dateformat`.
    static func heading(_ item: CoursewareTimelineItem, format: CoursewareTimeline.DateFormat) -> String {
        let day = Self.day(item.date)
        switch format {
        case .none:
            return item.title
        case .year:
            return day.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? ""
        case .date:
            return day.map { Self.formatted($0) } ?? item.date
        case .time:
            return item.time
        case .datetime:
            let date = day.map { Self.formatted($0) } ?? "--.--.----"
            return "\(date) \(item.time.isEmpty ? "--:--" : item.time)"
        }
    }

    private static func day(_ raw: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        return parser.date(from: raw)
    }

    private static func formatted(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .numeric, time: .omitted, timeZone: TimeZone(identifier: "UTC") ?? .gmt))
    }
}

// MARK: - Typewriter

/// Types its text once it appears. With reduced motion, on a frozen clock
/// (`studAppPinnedNow`) and for VoiceOver the whole text is there at once.
struct CoursewareTypewriterView: View {
    let typewriter: CoursewareTypewriter
    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion
    @Environment(\.studAppPinnedNow) private var pinnedNow
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 17
    @State private var shown: Int = 0

    private var isStill: Bool {
        self.reduceMotion || self.pinnedNow != nil
    }

    var body: some View {
        let characters = Array(self.typewriter.text)
        let visible = self.isStill ? characters.count : min(self.shown, characters.count)
        // The full text reserves the space, so nothing below jumps.
        Text(verbatim: self.typewriter.text)
            .font(self.font)
            .hidden()
            .overlay(alignment: .topLeading) {
                Text(verbatim: String(characters.prefix(visible))).font(self.font)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: self.typewriter.text))
            .task(id: self.typewriter) { await self.type(count: characters.count) }
    }

    private var font: Font {
        let size = self.bodySize * self.typewriter.scale
        return switch self.typewriter.font {
        // Lato scales by itself; the system faces scale through `bodySize`.
        case .standard, .trebuchet, .tahoma: StudAppFont.lato(size: 17 * self.typewriter.scale)
        case .typewriter: .system(size: size, design: .monospaced)
        case .georgia: .system(size: size, design: .serif)
        case .narrow: .system(size: size).width(.condensed)
        }
    }

    private func type(count: Int) async {
        guard self.isStill == false else { return }
        self.shown = 0
        while self.shown < count {
            try? await Task.sleep(for: .milliseconds(self.typewriter.characterDelay))
            if Task.isCancelled { return }
            self.shown += 1
        }
    }
}
