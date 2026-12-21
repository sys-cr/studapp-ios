//
// StudAppTileGrid.swift
// StudIpUI / Components
//
// Tiles side by side in rows of equal height. Not lazy: the handful of
// tiles is always laid out whole, so text keeps its size and identity
// while it grows (lazy grids unload what large text pushes off screen).
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI

/// Two tiles per row, one per row at accessibility text sizes, where a
/// half-width tile would break its title word by word.
public struct StudAppTileGrid<Content: View>: View {
    private let content: () -> Content

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates the grid around its tiles.
    public init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    public var body: some View {
        TileRowsLayout(columns: self.dynamicTypeSize.isAccessibilitySize ? 1 : 2, spacing: Spacing.s) {
            self.content()
        }
    }
}

/// Places subviews in rows; each row is as tall as its tallest tile.
private struct TileRowsLayout: Layout {
    let columns: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout Void) -> CGSize {
        let width = proposal.width ?? 0
        let heights = self.rowHeights(subviews: subviews, width: width)
        let total = heights.reduce(0, +) + self.spacing * CGFloat(max(heights.count - 1, 0))
        return CGSize(width: width, height: total)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        let column = self.columnWidth(for: bounds.width)
        let heights = self.rowHeights(subviews: subviews, width: bounds.width)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for index in self.indices(ofRow: row, count: subviews.count) {
                let x = bounds.minX + CGFloat(index % self.columns) * (column + self.spacing)
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    proposal: ProposedViewSize(width: column, height: height)
                )
            }
            y += height + self.spacing
        }
    }

    private func columnWidth(for width: CGFloat) -> CGFloat {
        (width - self.spacing * CGFloat(self.columns - 1)) / CGFloat(self.columns)
    }

    private func indices(ofRow row: Int, count: Int) -> Range<Int> {
        (row * self.columns) ..< min((row + 1) * self.columns, count)
    }

    private func rowHeights(subviews: Subviews, width: CGFloat) -> [CGFloat] {
        let column = self.columnWidth(for: width)
        let rows = (subviews.count + self.columns - 1) / self.columns
        return (0 ..< rows).map { row in
            self.indices(ofRow: row, count: subviews.count)
                .map { subviews[$0].sizeThatFits(ProposedViewSize(width: column, height: nil)).height }
                .max() ?? 0
        }
    }
}
