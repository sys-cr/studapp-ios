//
//  CoursewarePictureBlockViews.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Chart, gallery, dialog cards, before/after comparison, image map and
//  canvas, drawn natively. Pictures come from Stud.IP's file store through
//  the same loader as the pictures of text blocks; nothing is loaded from
//  another server.
//

import Charts
import StudIpCore
import StudIpUI
import SwiftUI

// MARK: - Picture from the file store

/// A picture of the instance, filling its frame once loaded.
struct CoursewareFilePicture: View {
    let fileId: String
    var contentMode: ContentMode = .fit

    @Environment(\.coursewareActions) private var actions
    @Environment(\.displayScale) private var displayScale
    @State private var picture: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let picture {
                Image(decorative: picture, scale: self.displayScale)
                    .resizable()
                    .aspectRatio(contentMode: self.contentMode)
            } else {
                Rectangle()
                    .fill(StudAppColor.backgroundSecondary)
                    .overlay {
                        if self.failed {
                            Image(systemName: "photo").foregroundStyle(StudAppColor.textSecondary)
                        } else {
                            ProgressView()
                        }
                    }
                    .aspectRatio(4 / 3, contentMode: .fit)
            }
        }
        .accessibilityHidden(true)
        .task(id: self.fileId) { await self.load() }
    }

    private func load() async {
        guard let loader = self.actions.images else {
            self.failed = true
            return
        }
        let maxPixel = Int(440 * self.displayScale)
        self.failed = false
        do {
            self.picture = try await loader.image(fileId: self.fileId, maxPixel: maxPixel).cgImage
        } catch {
            // Scrolled away: the next appearance loads again.
            self.failed = Task.isCancelled == false
        }
    }
}

// MARK: - Chart

struct CoursewareChartView: View {
    let chart: CoursewareChart

    private var isRound: Bool {
        [.pie, .doughnut, .polarArea].contains(self.chart.kind)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if self.chart.title.isEmpty == false {
                Text(verbatim: self.chart.title)
                    .font(StudAppFont.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            self.plot
                .frame(height: self.isRound ? 240 : 260)
                .accessibilityLabel(Text("feat.courseware.chart.a11y_label \(self.chart.title)"))
            if self.isRound { self.legend }
        }
    }

    private var maximum: Double {
        self.chart.entries.map { abs($0.value) }.max() ?? 0
    }

    /// Radius of a polar-area sector relative to the largest one. Small and
    /// zero values, also a chart of only zeros, keep a visible sliver.
    static func polarRadius(of value: Double, maximum: Double) -> Double {
        maximum > 0 ? max(0.05, abs(value) / maximum) : 0.05
    }

    @ViewBuilder
    private var plot: some View {
        let entries = Array(self.chart.entries.enumerated())
        switch self.chart.kind {
        case .bar:
            Chart(entries, id: \.offset) { _, entry in
                BarMark(x: .value("label", entry.label), y: .value("value", entry.value))
                    .foregroundStyle(self.fill(entry))
            }
        case .horizontalBar:
            Chart(entries, id: \.offset) { _, entry in
                BarMark(x: .value("value", entry.value), y: .value("label", entry.label))
                    .foregroundStyle(self.fill(entry))
            }
        case .line:
            Chart(entries, id: \.offset) { _, entry in
                LineMark(x: .value("label", entry.label), y: .value("value", entry.value))
                    .foregroundStyle(StudAppColor.textSecondary)
                PointMark(x: .value("label", entry.label), y: .value("value", entry.value))
                    .foregroundStyle(Color(hexString: entry.color) ?? .accentColor)
            }
        case .pie, .doughnut:
            Chart(entries, id: \.offset) { _, entry in
                SectorMark(
                    angle: .value("value", abs(entry.value)),
                    innerRadius: .ratio(self.chart.kind == .doughnut ? 0.55 : 0),
                    angularInset: 1
                )
                .foregroundStyle(self.fill(entry))
            }
        case .polarArea:
            Chart(entries, id: \.offset) { _, entry in
                SectorMark(
                    angle: .value("share", 1),
                    outerRadius: .ratio(Self.polarRadius(of: entry.value, maximum: self.maximum)),
                    angularInset: 1
                )
                .foregroundStyle(self.fill(entry))
            }
        }
    }

    /// Fills as the web draws them: the colour at 60 percent.
    private func fill(_ entry: CoursewareChart.Entry) -> Color {
        (Color(hexString: entry.color) ?? .accentColor).opacity(0.6)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ForEach(Array(self.chart.entries.enumerated()), id: \.offset) { _, entry in
                HStack(spacing: Spacing.s) {
                    Circle().fill(self.fill(entry)).frame(width: 12, height: 12).accessibilityHidden(true)
                    Text(verbatim: entry.label).font(StudAppFont.subheadline)
                    Spacer(minLength: Spacing.s)
                    Text(entry.value, format: .number).font(StudAppFont.subheadline.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Gallery

struct CoursewareGalleryView: View {
    let gallery: CoursewareGallery
    @Environment(\.coursewareActions) private var actions
    @State private var selection = 0

    var body: some View {
        switch self.gallery.layout {
        case .grid:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Spacing.s)], spacing: Spacing.s) {
                ForEach(self.gallery.pictures) { picture in
                    Button { self.open(picture) } label: {
                        VStack(alignment: .leading, spacing: Spacing.xs) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { CoursewareFilePicture(fileId: picture.id, contentMode: .fill) }
                                .clipShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                            self.caption(picture)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: self.label(picture)))
                }
            }
        case .carousel:
            VStack(alignment: .leading, spacing: Spacing.s) {
                TabView(selection: self.$selection) {
                    ForEach(Array(self.gallery.pictures.enumerated()), id: \.element.id) { index, picture in
                        Button { self.open(picture) } label: {
                            CoursewareFilePicture(fileId: picture.id)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: self.label(picture)))
                        .accessibilityValue(
                            Text("feat.courseware.gallery.position \(index + 1) \(self.gallery.pictures.count)")
                        )
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .frame(height: 260)
                .background(StudAppColor.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                if self.gallery.pictures.indices.contains(self.selection) {
                    self.caption(self.gallery.pictures[self.selection])
                }
            }
        }
    }

    @ViewBuilder
    private func caption(_ picture: CoursewareGallery.Picture) -> some View {
        if self.gallery.showsNames, picture.name.isEmpty == false {
            Text(verbatim: picture.name).font(StudAppFont.footnote).lineLimit(2)
        }
        if self.gallery.showsDescriptions, picture.description.isEmpty == false {
            Text(verbatim: picture.description).font(StudAppFont.footnote).foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private func label(_ picture: CoursewareGallery.Picture) -> String {
        picture.description.isEmpty ? picture.name : "\(picture.name), \(picture.description)"
    }

    private func open(_ picture: CoursewareGallery.Picture) {
        self.actions.openFile(CoursewareFileRequest(fileId: picture.id, title: picture.name, kind: .document))
    }
}

// MARK: - Dialog cards

/// One card at a time; tapping turns it over, the buttons move between cards.
struct CoursewareDialogCardsView: View {
    let cards: [CoursewareDialogCard]
    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion
    @State private var index = 0
    @State private var showsBack = false

    var body: some View {
        let card = self.cards[min(self.index, self.cards.count - 1)]
        VStack(spacing: Spacing.m) {
            ZStack {
                self.face(text: card.frontText, image: card.frontImage)
                    .opacity(self.showsBack ? 0 : 1)
                self.face(text: card.backText, image: card.backImage)
                    .opacity(self.showsBack ? 1 : 0)
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
            }
            .rotation3DEffect(.degrees(self.showsBack ? 180 : 0), axis: (x: 0, y: 1, z: 0))
            .contentShape(Rectangle())
            .onTapGesture(perform: self.flip)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: self.showsBack ? card.backText : card.frontText))
            .accessibilityValue(Text(self.showsBack ? "feat.courseware.cards.back" : "feat.courseware.cards.front"))
            .accessibilityHint(Text("feat.courseware.cards.flip"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text("feat.courseware.cards.flip"), self.flip)
            if self.cards.count > 1 { self.navigation }
        }
    }

    private func face(text: String, image: String?) -> some View {
        VStack(spacing: Spacing.m) {
            if let image {
                CoursewareFilePicture(fileId: image)
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            }
            Text(verbatim: text)
                .font(StudAppFont.title3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, minHeight: 200)
        .background(
            StudAppColor.backgroundSecondary,
            in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(StudAppColor.textSecondary.opacity(0.3), lineWidth: 1)
        )
    }

    private var navigation: some View {
        HStack {
            Button { self.move(by: -1) } label: {
                Image(systemName: "chevron.left").frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
            }
            .disabled(self.index == 0)
            .accessibilityLabel(Text("feat.courseware.cards.previous"))
            Spacer()
            Text("feat.courseware.cards.position \(self.index + 1) \(self.cards.count)")
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
            Spacer()
            Button { self.move(by: 1) } label: {
                Image(systemName: "chevron.right").frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
            }
            .disabled(self.index >= self.cards.count - 1)
            .accessibilityLabel(Text("feat.courseware.cards.next"))
        }
        .tint(StudAppColor.accentOnSoft)
    }

    private func flip() {
        withAnimation(self.reduceMotion ? nil : .easeInOut(duration: 0.4)) { self.showsBack.toggle() }
    }

    private func move(by offset: Int) {
        self.showsBack = false
        self.index = min(max(self.index + offset, 0), self.cards.count - 1)
    }
}

// MARK: - Before / after

/// The picture after, with the picture before laid over it up to the handle.
struct CoursewareComparisonView: View {
    let comparison: CoursewareComparison
    @State private var share = 0.5

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                CoursewareFilePicture(fileId: self.comparison.after, contentMode: .fill)
                    .frame(width: width, height: geometry.size.height)
                    .clipped()
                CoursewareFilePicture(fileId: self.comparison.before, contentMode: .fill)
                    .frame(width: width, height: geometry.size.height)
                    .clipped()
                    .mask(alignment: .leading) { Rectangle().frame(width: width * self.share) }
                Rectangle()
                    .fill(.white)
                    .frame(width: 3)
                    .shadow(radius: 2)
                    .offset(x: width * self.share - 1.5)
                Circle()
                    .fill(.white)
                    .frame(width: 32, height: 32)
                    .overlay { Image(systemName: "arrow.left.and.right").foregroundStyle(.black) }
                    .shadow(radius: 2)
                    .offset(x: width * self.share - 16)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                self.share = min(max(value.location.x / max(width, 1), 0), 1)
            })
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(alignment: .top) { self.labels }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("feat.courseware.comparison.label"))
        .accessibilityValue(Text("feat.courseware.comparison.value \(Int((self.share * 100).rounded()))"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: self.share = min(self.share + 0.1, 1)
            case .decrement: self.share = max(self.share - 0.1, 0)
            @unknown default: break
            }
        }
    }

    private var labels: some View {
        HStack {
            Text("feat.courseware.comparison.before")
            Spacer()
            Text("feat.courseware.comparison.after")
        }
        .font(StudAppFont.caption.weight(.semibold))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.8), radius: 2)
        .padding(Spacing.s)
    }
}

// MARK: - Image map

/// The picture with its areas drawn on top; each area with a target is a button.
struct CoursewareImageMapView: View {
    let map: CoursewareImageMap
    @Environment(\.coursewareActions) private var actions
    @Environment(\.openURL) private var openURL

    var body: some View {
        CoursewareFilePicture(fileId: self.map.image)
            .overlay {
                GeometryReader { geometry in
                    let scale = geometry.size.width / CoursewareImageMap.canvasWidth
                    ForEach(Array(self.map.areas.enumerated()), id: \.offset) { _, area in
                        self.area(area, scale: scale)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
    }

    @ViewBuilder
    private func area(_ area: CoursewareImageMap.Area, scale: CGFloat) -> some View {
        let frame = area.outline.frame
        let shape = AnyShape(Self.shape(area.outline))
        let content = shape
            .fill(area.fill.flatMap { Color(hexString: $0) } ?? .clear)
            .overlay {
                if area.text.isEmpty == false {
                    Text(verbatim: area.text)
                        .font(.system(size: max(8, 14 * scale)))
                        .foregroundStyle(Color(hexString: area.textColor) ?? .black)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .padding(2)
                }
            }
            .frame(width: frame.width * scale, height: frame.height * scale)
            .contentShape(shape)
            .position(x: frame.midX * scale, y: frame.midY * scale)
        switch area.target {
        case let .external(url):
            content
                .onTapGesture { self.openURL(url) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: area.title.isEmpty ? area.text : area.title))
                .accessibilityAddTraits(.isLink)
        case let .page(id) where self.actions.containsPage(id):
            content
                .onTapGesture { self.actions.openPage(id) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: area.title.isEmpty ? area.text : area.title))
                .accessibilityAddTraits(.isButton)
        default:
            content.accessibilityHidden(area.text.isEmpty)
        }
    }

    private static func shape(_ outline: CoursewareImageMap.Outline) -> any Shape {
        switch outline {
        case .rect: Rectangle()
        case .circle, .ellipse: Ellipse()
        }
    }
}

// MARK: - Canvas

/// The canvas's title and background; drawing happens in the web.
struct CoursewareCanvasView: View {
    let canvas: CoursewareCanvas
    let blockTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            if self.canvas.title.isEmpty == false {
                Text(verbatim: self.canvas.title).font(StudAppFont.headline).accessibilityAddTraits(.isHeader)
            }
            if let image = self.canvas.image {
                CoursewareFilePicture(fileId: image)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            }
            CoursewareFallbackRow(
                fallback: CoursewareFallback(reason: .needsWeb, blockType: "canvas"),
                title: self.blockTitle
            )
        }
    }
}
