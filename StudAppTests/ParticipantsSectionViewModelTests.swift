//
//  ParticipantsSectionViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class ParticipantsSectionViewModelTests: XCTestCase {
    private struct LoadError: Error {}

    private typealias Membership = ParticipantsSectionViewModel.Membership

    private func makeViewModel(
        orgId: String? = "org",
        memberships: @escaping () throws -> [Membership],
        members: @escaping () throws -> [CourseMember] = { [] }
    ) -> ParticipantsSectionViewModel {
        ParticipantsSectionViewModel(
            courseId: "course1",
            loaders: .init(
                currentOrgId: { orgId },
                courseTitle: { _, _ in "Algorithmen" },
                memberships: { _ in try memberships() },
                members: { _, _ in try members() }
            ),
            composers: .init(
                contact: { MessageComposerViewModel(initialRecipients: [$0]) },
                massMail: { courseId, title, orgId in
                    LecturerComposerViewModel(mode: .massMail, courseId: courseId, courseTitle: title, orgId: orgId)
                }
            )
        )
    }

    // MARK: - Role gate

    func test_lecturerOfCourseIsDetected() {
        let memberships = [Membership(id: "course1_user", permission: "dozent")]
        XCTAssertTrue(ParticipantsSectionViewModel.isLecturer(ofCourse: "course1", memberships: memberships))
    }

    func test_tutorOfCourseIsDetected() {
        let memberships = [Membership(id: "course1_user", permission: "tutor")]
        XCTAssertTrue(ParticipantsSectionViewModel.isLecturer(ofCourse: "course1", memberships: memberships))
    }

    func test_studentOrOtherCourseIsNotLecturer() {
        let memberships = [
            Membership(id: "course1_user", permission: "autor"),
            Membership(id: "course2_user", permission: "dozent")
        ]
        XCTAssertFalse(ParticipantsSectionViewModel.isLecturer(ofCourse: "course1", memberships: memberships))
    }

    // MARK: - Load

    func test_lecturerLoadsRoster() async {
        let member = CourseMember(id: "u1", name: "Ada", permission: "autor")
        let viewModel = self.makeViewModel(
            memberships: { [Membership(id: "course1_me", permission: "dozent")] },
            members: { [member] }
        )
        await viewModel.load()
        XCTAssertTrue(viewModel.showsSection)
        XCTAssertEqual(viewModel.sectionState, .loaded([member]))
        XCTAssertEqual(viewModel.courseTitle, "Algorithmen")
    }

    func test_emptyRosterShowsEmptyState() async {
        let viewModel = self.makeViewModel(memberships: { [Membership(id: "course1_me", permission: "tutor")] })
        await viewModel.load()
        XCTAssertEqual(viewModel.sectionState, .empty)
    }

    func test_rosterFailureShowsError() async {
        let viewModel = self.makeViewModel(
            memberships: { [Membership(id: "course1_me", permission: "dozent")] },
            members: { throw LoadError() }
        )
        await viewModel.load()
        XCTAssertEqual(viewModel.sectionState, .error)
    }

    func test_studentNeverSeesSection() async {
        var rosterLoaded = false
        let viewModel = self.makeViewModel(
            memberships: { [Membership(id: "course1_me", permission: "autor")] },
            members: { rosterLoaded = true; return [] }
        )
        await viewModel.load()
        XCTAssertTrue(viewModel.roleResolved)
        XCTAssertFalse(viewModel.showsSection)
        XCTAssertFalse(rosterLoaded)
    }

    func test_membershipFailure_showsAnError_andRetryLoads() async {
        var isOffline = true
        let viewModel = self.makeViewModel(memberships: {
            if isOffline { throw LoadError() }
            return [Membership(id: "course1_me", permission: "dozent")]
        })
        await viewModel.load()
        XCTAssertFalse(viewModel.showsSection)
        XCTAssertEqual(viewModel.failureKey, "feat.courses.participants.error.message")

        isOffline = false
        await viewModel.load()
        XCTAssertTrue(viewModel.showsSection)
        XCTAssertNil(viewModel.failureKey)
    }

    func test_missingSession_showsAnError() async {
        let viewModel = self.makeViewModel(orgId: nil, memberships: { XCTFail("unexpected"); return [] })
        await viewModel.load()
        XCTAssertFalse(viewModel.showsSection)
        XCTAssertEqual(viewModel.failureKey, "feat.courses.detail.error.no_session")
    }

    // MARK: - Composers

    func test_messageAllOpensMassMailForCourse() async {
        let viewModel = self.makeViewModel(memberships: { [Membership(id: "course1_me", permission: "dozent")] })
        await viewModel.load()
        viewModel.messageAll()
        XCTAssertEqual(viewModel.massMailComposer?.courseTitle, "Algorithmen")
        XCTAssertEqual(viewModel.massMailComposer?.orgId, "org")
    }

    func test_messageMemberOpensComposerWithRecipient() async {
        let viewModel = self.makeViewModel(memberships: { [Membership(id: "course1_me", permission: "dozent")] })
        await viewModel.load()
        viewModel.messageMember(CourseMember(id: "u1", name: "Ada", permission: "autor"))
        XCTAssertEqual(viewModel.contactComposer?.recipients.map(\.id), ["u1"])
    }
}
