//
//  SessionReminderSchedulerTests.swift
//  StudIpPlatformTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

#if canImport(UserNotifications)
    @testable import StudIpCore
    @testable import StudIpPlatform
    import UserNotifications
    import XCTest

    final class SessionReminderSchedulerTests: XCTestCase {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)

        private func reminder(_ id: String, location: String? = "A310") -> SessionReminder {
            SessionReminder(
                eventId: id,
                fireDate: self.now.addingTimeInterval(3_600),
                start: self.now.addingTimeInterval(5_400),
                title: "Mediävistik II",
                location: location,
                leadTime: .minutes30
            )
        }

        private func makeScheduler(_ center: FakeCenter) -> SessionReminderScheduler {
            SessionReminderScheduler(
                center: center,
                strings: SessionReminderStrings(body: { lead, location in
                    "in \(lead.rawValue)" + (location.map { " · \($0)" } ?? "")
                })
            )
        }

        func test_replace_addsOneRequestPerReminder_withContent() async {
            let center = FakeCenter()
            await self.makeScheduler(center).replace(with: [self.reminder("a"), self.reminder("b", location: nil)])

            let requests = center.pending.sorted { $0.identifier < $1.identifier }
            XCTAssertEqual(requests.map(\.identifier), ["session-reminder.a", "session-reminder.b"])
            XCTAssertEqual(requests[0].content.title, "Mediävistik II")
            XCTAssertEqual(requests[0].content.body, "in 30 · A310")
            XCTAssertEqual(requests[1].content.body, "in 30")
            let trigger = requests[0].trigger as? UNCalendarNotificationTrigger
            XCTAssertEqual(trigger?.nextTriggerDate(), self.now.addingTimeInterval(3_600))
            XCTAssertEqual(trigger?.dateComponents.timeZone, Calendar.current.timeZone)
            XCTAssertEqual(trigger?.repeats, false)
        }

        func test_replace_removesOwnStaleRequests_keepsForeignOnes() async {
            let center = FakeCenter()
            center.pending = [
                UNNotificationRequest(
                    identifier: "session-reminder.old",
                    content: UNNotificationContent(),
                    trigger: nil
                ),
                UNNotificationRequest(identifier: "new-files", content: UNNotificationContent(), trigger: nil)
            ]

            await self.makeScheduler(center).replace(with: [self.reminder("a")])

            XCTAssertEqual(
                Set(center.pending.map(\.identifier)),
                ["new-files", "session-reminder.a"]
            )
        }

        func test_removeAll_removesOnlyReminders() async {
            let center = FakeCenter()
            center.pending = [
                UNNotificationRequest(identifier: "session-reminder.a", content: UNNotificationContent(), trigger: nil),
                UNNotificationRequest(identifier: "new-files", content: UNNotificationContent(), trigger: nil)
            ]

            await self.makeScheduler(center).removeAll()

            XCTAssertEqual(center.pending.map(\.identifier), ["new-files"])
        }

        /// A notification centre that never answers must not hold a sign-out,
        /// nor keep the reminders of the account that left.
        func test_withdrawEverything_needsNoAnswerFromTheCentre() async {
            let center = FakeCenter()
            center.pending = [
                UNNotificationRequest(identifier: "session-reminder.a", content: UNNotificationContent(), trigger: nil)
            ]
            center.firstReadDelay = .seconds(60)
            let scheduler = self.makeScheduler(center)
            let stuck = Task { await scheduler.removeAll() }
            while center.reads == 0 {
                await Task.yield()
            }

            scheduler.withdrawEverything()

            XCTAssertTrue(center.pending.isEmpty)
            stuck.cancel()
        }

        /// A second `replace` arriving while the first is suspended in
        /// reading the pending requests waits for it, so the second plan
        /// is the one that stays.
        func test_concurrentReplace_runsOneAfterAnother_lastPlanWins() async {
            let center = FakeCenter()
            center.firstReadDelay = .milliseconds(100)
            let scheduler = self.makeScheduler(center)

            let first = Task { await scheduler.replace(with: [self.reminder("a")]) }
            while center.reads == 0 {
                await Task.yield()
            }
            await scheduler.replace(with: [self.reminder("b")])
            await first.value

            XCTAssertEqual(center.pending.map(\.identifier), ["session-reminder.b"])
        }
    }

    private final class FakeCenter: PendingNotificationScheduling, @unchecked Sendable {
        var pending: [UNNotificationRequest] = []
        /// Suspends the first read for this long, after taking its snapshot.
        var firstReadDelay: Duration?
        private(set) var reads = 0

        func pendingNotificationRequests() async -> [UNNotificationRequest] {
            let snapshot = self.pending
            self.reads += 1
            if self.reads == 1, let firstReadDelay {
                try? await Task.sleep(for: firstReadDelay)
            }
            return snapshot
        }

        func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
            self.pending.removeAll { identifiers.contains($0.identifier) }
        }

        func removeAllPendingNotificationRequests() {
            self.pending.removeAll()
        }

        func add(_ request: UNNotificationRequest) async throws {
            self.pending.removeAll { $0.identifier == request.identifier }
            self.pending.append(request)
        }
    }
#endif
