//
// NextEventWidget.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Families: Small, Medium, Large and the three lock-screen accessories.
//

import StudIpUI
import SwiftUI
import WidgetKit

struct NextEventWidget: Widget {
    let kind: String = "de.studapp2.open.widgets.next-event"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: self.kind, provider: NextEventProvider()) { entry in
            NextEventWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName(Text("widget.next_event.display_name"))
        .description(Text("widget.next_event.description"))
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryInline,
            .accessoryCircular,
            .accessoryRectangular
        ])
    }
}

/// Top-level view switch between family variants. SwiftUI detects the
/// family via `@Environment(\.widgetFamily)`.
struct NextEventWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextEventEntry

    var body: some View {
        switch self.family {
        case .systemSmall:
            NextEventSmallView(entry: self.entry)
        case .systemMedium:
            NextEventMediumView(entry: self.entry)
        case .systemLarge:
            NextEventLargeView(entry: self.entry)
        case .accessoryInline:
            NextEventAccessoryInlineView(entry: self.entry)
        case .accessoryCircular:
            NextEventAccessoryCircularView(entry: self.entry)
        case .accessoryRectangular:
            NextEventAccessoryRectangularView(entry: self.entry)
        default:
            // Fallback for any new size class iOS introduces.
            NextEventSmallView(entry: self.entry)
        }
    }
}

#if DEBUG

    #Preview("Small – three events", as: .systemSmall) {
        NextEventWidget()
    } timeline: {
        NextEventEntry.sample()
    }

    #Preview("Medium – three events", as: .systemMedium) {
        NextEventWidget()
    } timeline: {
        NextEventEntry.sample()
    }

    #Preview("Large", as: .systemLarge) {
        NextEventWidget()
    } timeline: {
        NextEventEntry.sample()
    }

    #Preview("Lock – Rectangular", as: .accessoryRectangular) {
        NextEventWidget()
    } timeline: {
        NextEventEntry.sample()
    }

    #Preview("Lock – Circular", as: .accessoryCircular) {
        NextEventWidget()
    } timeline: {
        NextEventEntry.sample()
    }

    #Preview("Lock – Inline", as: .accessoryInline) {
        NextEventWidget()
    } timeline: {
        NextEventEntry.sample()
    }

    #Preview("Small – empty", as: .systemSmall) {
        NextEventWidget()
    } timeline: {
        NextEventEntry(date: Date(), upcomingEvents: [], isStale: false)
    }

    #Preview("Small – stale cache", as: .systemSmall) {
        NextEventWidget()
    } timeline: {
        NextEventEntry(date: Date(), upcomingEvents: [], isStale: true)
    }

#endif

/// Secondary text in the home-screen families: the contrast-checked app
/// token in full color, the system hierarchy when the system tints or
/// renders the widget vibrant (the token's gray would lose the hierarchy).
private struct WidgetSecondaryText: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        if self.renderingMode == .fullColor {
            content.foregroundStyle(StudAppColor.textSecondary)
        } else {
            content.foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// Applies `WidgetSecondaryText` to home-screen widget text.
    func widgetSecondaryText() -> some View {
        modifier(WidgetSecondaryText())
    }
}
