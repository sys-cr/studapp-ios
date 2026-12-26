//
//  HomeLayoutRepositoryTests.swift
//  StudIpPlatformTests / Preferences
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpPlatform
import XCTest

@MainActor
final class HomeLayoutRepositoryTests: XCTestCase {
    private let suiteName = "home-layout-repository-tests"
    private var defaults: UserDefaults!

    override func setUp() async throws {
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    override func tearDown() async throws {
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    private func makeActiveRepository(orgId: String = "org1") -> HomeLayoutRepository {
        let repository = HomeLayoutRepository(defaults: self.defaults)
        repository.activate(orgId: orgId)
        return repository
    }

    func test_defaultsWithoutStoredLayout() {
        let repository = self.makeActiveRepository()
        XCTAssertEqual(repository.visibleSlots(), HomeWidgetSlot.defaultVisible())
        XCTAssertEqual(repository.slotOrder(), HomeWidgetSlot.allCases)
    }

    func test_visibleSlotsRoundTripPerOrg() {
        let repository = self.makeActiveRepository()
        repository.setVisibleSlots([.today, .mensa])
        XCTAssertEqual(repository.visibleSlots(), [.today, .mensa])
        repository.activate(orgId: "org2")
        XCTAssertEqual(repository.visibleSlots(), HomeWidgetSlot.defaultVisible())
    }

    func test_slotOrderRoundTrip() {
        let repository = self.makeActiveRepository()
        repository.setSlotOrder([.mensa, .today, .announcements])
        XCTAssertEqual(Array(repository.slotOrder().prefix(3)), [.mensa, .today, .announcements])
    }

    /// A tile without content right now is not on the list being sorted and
    /// must not sink to its end.
    func test_rearrangingTheShownSlots_leavesTheOthersInPlace() {
        XCTAssertEqual(
            HomeLayoutRepository.order(
                [.today, .recentCourses, .announcements, .forum, .mensa],
                withShownSlots: [.mensa, .today, .announcements]
            ),
            [.mensa, .recentCourses, .today, .forum, .announcements]
        )
    }

    func test_slotsMissingFromAStoredOrder_followAtTheEnd() {
        let repository = self.makeActiveRepository()
        repository.setSlotOrder(HomeWidgetSlot.allCases.filter { $0 != .forum }.reversed())
        XCTAssertEqual(repository.slotOrder().last, .forum)
        XCTAssertEqual(Set(repository.slotOrder()), Set(HomeWidgetSlot.allCases))
    }

    func test_removedSlotRawValueIsDropped() {
        XCTAssertNil(HomeWidgetSlot.parseLegacyRawValue("promo"))
    }

    func test_legacyRawValueMapsToPinnedCourses() {
        XCTAssertEqual(HomeWidgetSlot.parseLegacyRawValue("lecturerQuickActions"), .pinnedCourses)
        XCTAssertNil(HomeWidgetSlot.parseLegacyRawValue("unknown"))
    }

    func test_resetToDefaultDropsCustomOrder() {
        let repository = self.makeActiveRepository()
        repository.setVisibleSlots([.mensa])
        repository.setSlotOrder([.mensa, .today])
        XCTAssertEqual(repository.resetToDefault(), HomeWidgetSlot.defaultVisible())
        XCTAssertEqual(repository.slotOrder(), HomeWidgetSlot.allCases)
    }

    func test_clearAndDeactivateFallBackToDefaults() {
        let repository = self.makeActiveRepository()
        repository.setVisibleSlots([.mensa])
        repository.clear()
        XCTAssertEqual(repository.visibleSlots(), HomeWidgetSlot.defaultVisible())
        repository.setVisibleSlots([.mensa])
        repository.deactivate()
        XCTAssertEqual(repository.visibleSlots(), HomeWidgetSlot.defaultVisible())
        repository.setVisibleSlots([.today])
        repository.activate(orgId: "org1")
        XCTAssertEqual(repository.visibleSlots(), [.mensa])
    }
}
