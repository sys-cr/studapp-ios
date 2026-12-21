//
//  CoursewareContentsSheet.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Table of contents: the whole tree indented by level; from the fourth
//  level on the indent stays put. VoiceOver hears the level ("Level 2")
//  and "locked" instead of only a lock symbol. A tree cut at 2 000 pages
//  ends with the jump to the web.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct CoursewareContentsSheet: View {
    let model: CoursewareReaderModel
    let onOpen: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    /// Deepest level that is still indented further.
    static let maxIndentLevel = 3

    var body: some View {
        NavigationStack {
            List {
                if let tree = self.model.tree {
                    ForEach(tree.order) { node in
                        self.row(node, depth: tree.depth(of: node.id))
                    }
                    if tree.isTruncated, let url = self.model.context.webURL(
                        unitId: self.model.unit.id,
                        elementId: nil
                    ) {
                        CoursewareWebButton(url: url, title: "feat.courseware.contents.more")
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(Text("feat.courseware.contents.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close") { self.dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ node: CoursewareNode, depth: Int) -> some View {
        let isCurrent = node.id == self.model.currentId
        return Button { self.onOpen(node.id) } label: {
            HStack(spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: node.title)
                        .font(depth == 0 ? StudAppFont.headline : StudAppFont.body)
                        .fontWeight(isCurrent ? .bold : nil)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if node.canVisit == false { CoursewareLockLabel() }
                }
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .foregroundStyle(StudAppColor.accentOnSoft)
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, CGFloat(min(depth, Self.maxIndentLevel)) * Spacing.l)
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: node.title))
        .accessibilityValue(Text(Self.a11yValue(depth: depth, locked: node.canVisit == false, current: isCurrent)))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }

    static func a11yValue(depth: Int, locked: Bool, current: Bool) -> LocalizedStringKey {
        switch (locked, current) {
        case (true, _): "feat.courseware.contents.level.locked \(depth + 1)"
        case (false, true): "feat.courseware.contents.level.current \(depth + 1)"
        case (false, false): "feat.courseware.contents.level \(depth + 1)"
        }
    }
}
