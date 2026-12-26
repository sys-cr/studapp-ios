//
//  UpcomingEvents.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import StudIpCore

/// Brings the session cache and what the system shows from it, the
/// home-screen widget and the reminders, in step with the server. Runs when
/// the app becomes active and in the background refresh, so a session
/// cancelled meanwhile does not still remind.
enum UpcomingEvents {
    /// `epoch` is the session the caller started in: after a sign-out
    /// nothing of the previous account is published.
    static func refresh(
        orgId: String,
        eventSyncService: EventSyncService,
        eventRepository: any EventRepository,
        courseRepository: any CourseRepository,
        epoch: SessionEpoch.Token
    ) async {
        await eventSyncService.syncAggregated(orgId: orgId)
        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: orgId,
            repository: eventRepository,
            courseRepository: courseRepository,
            syncedAt: eventSyncService.lastSuccessfulSync(orgId: orgId),
            epoch: epoch
        )
        await SessionReminders.refresh(orgId: orgId, repository: eventRepository, epoch: epoch)
    }
}
