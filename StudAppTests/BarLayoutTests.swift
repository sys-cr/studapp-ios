//
//  BarLayoutTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import StudIpUI
import SwiftUI
import UIKit
import XCTest

/// Heights of shared controls at the normal and at a very large text size.
@MainActor
final class BarLayoutTests: XCTestCase {
    func test_editModeBar_growsWithTheText() {
        XCTAssertEqual(self.height(of: self.editBar("feat.messages.bulk.done"), .large), 56, accuracy: 0.5)
        XCTAssertGreaterThan(
            self.height(of: self.editBar("feat.messages.bulk.mark_all_unread"), .accessibility3), 100,
            "both actions, below each other"
        )
    }

    func test_clearButton_doesNotChangeTheSearchField() {
        let empty = StudAppSearchField(
            text: .constant(""),
            placeholder: "tab.home.title",
            clearA11yLabel: "common.cancel"
        )
        let filled = StudAppSearchField(
            text: .constant("Klausur"), placeholder: "tab.home.title", clearA11yLabel: "common.cancel"
        )
        XCTAssertEqual(self.height(of: empty, .large), 44, accuracy: 0.5)
        XCTAssertEqual(self.height(of: filled, .large), 44, accuracy: 0.5)
    }

    private func editBar(_ primaryTitle: LocalizedStringKey) -> some View {
        StudAppEditModeBar(
            leadingTitle: "feat.messages.bulk.done", leadingIcon: "xmark", leadingEnabled: true, leadingAction: {},
            primaryTitle: primaryTitle, primaryEnabled: true, primaryAction: {}
        )
    }

    private func height(of view: some View, _ size: DynamicTypeSize) -> CGFloat {
        let host = UIHostingController(rootView: view.dynamicTypeSize(size).environment(
            \.locale,
            Locale(identifier: "de")
        ))
        return host.sizeThatFits(in: CGSize(width: 375, height: 800)).height
    }
}
