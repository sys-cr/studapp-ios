//
//  StudAppIPadShellTests.swift
//  StudAppUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The iPad shell in the real app with the seeded session: the collapsed
//  sidebar opens again from the header, and what is open in a section
//  survives a section switch and a window that becomes narrow and wide
//  again. iPad only; skipped on the iPhone, which has neither.
//

import XCTest

final class StudAppIPadShellTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        try super.setUpWithError()
        self.continueAfterFailure = false
        self.app = XCUIApplication()
        self.app.launchArguments += ["--ui-test-mode=seeded_session"]
        self.app.launch()
        try XCTSkipIf(
            UIDevice.current.userInterfaceIdiom != .pad, "the sidebar shell needs an iPad"
        )
        // A window keeps its size from the previous run.
        XCTAssertTrue(self.app.windows.firstMatch.waitForExistence(timeout: 30))
        if self.app.windows.firstMatch.frame.width < 700 { try self.resizeWindow(narrow: false) }
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    // MARK: - Sidebar

    func test_collapsedSidebar_reopensFromTheHeader() {
        XCUIDevice.shared.orientation = .landscapeLeft
        self.openSidebar()
        self.shoot("sidebar-open")

        self.collapseSidebar()
        self.shoot("sidebar-collapsed")
        XCTAssertTrue(self.sidebarButton.isHittable)

        self.sidebarButton.tap()
        XCTAssertTrue(self.section(3).waitForExistence(timeout: 10))
        XCTAssertFalse(self.sidebarButton.exists, "two ways to the open sidebar")
        self.shoot("sidebar-reopened")
    }

    /// The button stands on pushed pages too, next to the back button.
    func test_collapsedSidebar_reopensFromAPushedPage() {
        XCUIDevice.shared.orientation = .landscapeLeft
        self.openSidebar()
        self.section(0).tap()
        self.element("pinned_courses.card.open.ui-test-course").tap()
        self.collapseSidebar()
        self.shoot("sidebar-collapsed-on-course")
        self.sidebarButton.tap()
        XCTAssertTrue(self.section(3).waitForExistence(timeout: 10))
    }

    /// The swipe starts at the edge of the page, which is not the edge of
    /// the screen while the sidebar is open.
    func test_backSwipe_worksBesideTheOpenSidebar() {
        XCUIDevice.shared.orientation = .landscapeLeft
        self.openSidebar()
        self.section(0).tap()
        self.element("pinned_courses.card.open.ui-test-course").tap()
        let course = self.element("course.detail.card.tools")
        let page = self.app.windows.firstMatch
        let sidebarEdge = self.app.navigationBars["Stud.App"].frame.maxX
        let start = page.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: sidebarEdge + 10, dy: page.frame.midY))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 300, dy: 0)))
        XCTAssertTrue(course.waitForNonExistence(timeout: 10), "the course is still open")
        XCTAssertTrue(self.section(0).exists)
    }

    // MARK: - Unsaved work

    func test_draftSheet_survivesNarrowAndWideWindow() throws {
        self.openSidebar()
        self.section(3).tap()
        self.openComposer()
        let body = self.app.textViews.firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 10))
        body.tap()
        body.typeText("Halb geschrieben")
        self.shoot("composer-wide")

        self.hideKeyboard()
        try self.resizeWindow(narrow: true)
        self.shoot("composer-narrow")
        XCTAssertEqual(self.app.textViews.firstMatch.value as? String, "Halb geschrieben")

        self.hideKeyboard()
        try self.resizeWindow(narrow: false)
        self.shoot("composer-wide-again")
        XCTAssertEqual(self.app.textViews.firstMatch.value as? String, "Halb geschrieben")
    }

    func test_viewModeAndOpenEvent_surviveSectionSwitchAndWindow() throws {
        self.openSidebar()
        self.section(1).tap()
        let week = self.app.segmentedControls.buttons.element(boundBy: 1)
        XCTAssertTrue(week.waitForExistence(timeout: 10))
        week.tap()
        self.section(3).tap()
        self.section(1).tap()
        XCTAssertTrue(week.isSelected, "the timetable went back to the list")
        self.shoot("week-after-switch")

        try self.resizeWindow(narrow: true)
        XCTAssertTrue(week.waitForExistence(timeout: 10))
        XCTAssertTrue(week.isSelected)
        self.shoot("week-narrow")
        try self.resizeWindow(narrow: false)
        XCTAssertTrue(week.isSelected)
    }

    func test_pushedCourse_survivesSectionSwitchAndWindow() throws {
        self.openSidebar()
        self.section(0).tap()
        self.element("pinned_courses.card.open.ui-test-course").tap()
        let course = self.element("course.detail.card.tools")
        self.section(3).tap()
        self.section(0).tap()
        self.section(4).tap()
        self.shoot("course-after-switch")
        XCTAssertTrue(course.waitForExistence(timeout: 10))

        try self.resizeWindow(narrow: true)
        self.shoot("course-narrow")
        XCTAssertTrue(course.waitForExistence(timeout: 10))
        try self.resizeWindow(narrow: false)
        XCTAssertTrue(course.waitForExistence(timeout: 10))
    }

    func test_settingsPage_survivesNarrowAndWideWindow() throws {
        self.element("home.profile").tap()
        self.element("settings.page.privacy").tap()
        let page = self.element("settings.toggle.spotlight")
        self.shoot("settings-page-wide")
        try self.resizeWindow(narrow: true)
        self.shoot("settings-page-narrow")
        XCTAssertTrue(page.waitForExistence(timeout: 10))
        try self.resizeWindow(narrow: false)
        XCTAssertTrue(page.waitForExistence(timeout: 10))
    }

    // MARK: - Helpers

    private var sidebarButton: XCUIElement {
        self.app.buttons["shell.sidebar.show"].firstMatch
    }

    private func section(_ index: Int) -> XCUIElement {
        self.app.buttons["shell.sidebar.\(index)"].firstMatch
    }

    private func element(_ identifier: String) -> XCUIElement {
        let element = self.app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(identifier) is missing")
        return element
    }

    private func openSidebar() {
        guard self.section(0).waitForExistence(timeout: 20) == false else { return }
        self.sidebarButton.tap()
        XCTAssertTrue(self.section(0).waitForExistence(timeout: 10))
    }

    private func collapseSidebar() {
        self.app.navigationBars["Stud.App"].buttons.firstMatch.tap()
        XCTAssertTrue(self.sidebarButton.waitForExistence(timeout: 10), "no way back to the sidebar")
    }

    private func openComposer() {
        self.app.buttons.matching(identifier: "navbar.action_menu").firstMatch.tap()
        self.app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'verfassen' OR label CONTAINS[c] 'message'"))
            .firstMatch.tap()
    }

    /// The keyboard covers the corner of the window; its last key puts it away.
    private func hideKeyboard() {
        let keyboard = self.app.keyboards.firstMatch
        guard keyboard.exists else { return }
        keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.92)).tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
    }

    /// Drags the window's corner: narrow enough for the compact size class,
    /// or back to the full screen.
    private func resizeWindow(narrow: Bool) throws {
        let window = self.app.windows.firstMatch
        let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let frame = window.frame
        let origin = screen.coordinate(withNormalizedOffset: .zero)
        let corner = origin.withOffset(CGVector(dx: frame.maxX - 6, dy: frame.maxY - 6))
        let target = narrow
            ? origin.withOffset(CGVector(dx: frame.minX + 380, dy: frame.maxY - 60))
            : origin.withOffset(CGVector(dx: screen.frame.maxX - 2, dy: screen.frame.maxY - 2))
        corner.press(forDuration: 0.4, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.5)
        let predicate = NSPredicate { _, _ in (window.frame.width < 600) == narrow }
        let resized = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        try XCTSkipIf(
            XCTWaiter().wait(for: [resized], timeout: 10) != .completed,
            "this iPadOS version does not resize windows by their corner"
        )
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        self.add(shot)
    }
}
