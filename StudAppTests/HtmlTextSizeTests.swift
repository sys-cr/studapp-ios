//
//  HtmlTextSizeTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpUI
import SwiftUI
import UIKit
import XCTest

@MainActor
final class HtmlTextSizeTests: XCTestCase {
    func test_textSize_followsTheTypeSize_fromTheDesignSizeOn() {
        XCTAssertEqual(SafeHtmlTextSize.points(for: .large), SafeHtmlTextSize.base)
        XCTAssertLessThan(SafeHtmlTextSize.points(for: .small), SafeHtmlTextSize.base)
        XCTAssertGreaterThan(SafeHtmlTextSize.points(for: .accessibility3), 2 * SafeHtmlTextSize.base)
    }

    func test_renderedText_growsWithTheTypeSize() async throws {
        let normal = try await self.renderedHeight(.large)
        let large = try await self.renderedHeight(.accessibility3)
        XCTAssertGreaterThan(large, 1.5 * normal)
    }

    private func renderedHeight(_ size: DynamicTypeSize) async throws -> CGFloat {
        let loaded = self.expectation(description: "loaded")
        loaded.assertForOverFulfill = false
        let view = SafeHtmlBodyView(html: "<h1>Titel</h1><p>Text</p><pre>code</pre>", onLoaded: { loaded.fulfill() })
            .dynamicTypeSize(size)
        let host = UIHostingController(rootView: view)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        await self.fulfillment(of: [loaded], timeout: 20)
        let web = try XCTUnwrap(Self.webView(in: host.view))
        return web.intrinsicContentSize.height
    }

    private static func webView(in view: UIView) -> ContentSizingWebView? {
        (view as? ContentSizingWebView) ?? view.subviews.lazy.compactMap { self.webView(in: $0) }.first
    }
}
