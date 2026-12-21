//
//  FileProviderAppGroupWriter.swift
//  StudApp
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  App-side counterpart of the File Provider extension: publishes the
//  signed-in session to the shared app group, registers the app's
//  location in the Files app, and removes both on sign-out and local data
//  erasure.
//

import FileProvider
import OSLog
import StudIpCore
import StudIpPlatform

/// Writes the File Provider's app-group state and manages its domain.
enum FileProviderAppGroupWriter {
    private static let logger = Logger(subsystem: "de.studapp2.open", category: "fileprovider")

    private static func makeDomain() -> NSFileProviderDomain {
        NSFileProviderDomain(
            identifier: FileProviderDomainIdentity.identifier,
            displayName: String(localized: "fileprovider.domain.display_name")
        )
    }

    /// Publishes the session's organisation and base URL and registers the
    /// Files-app location. Idempotent; called on sign-in, on a cold start
    /// with an existing session, and when the organisation record changes.
    ///
    /// `epoch` is the session the caller started in. After a sign-out the
    /// location must stay gone, so a stale call publishes nothing, and one
    /// overtaken by the sign-out while the domain was being added removes
    /// it again.
    static func publish(session: SessionState, epoch: SessionEpoch.Token) async {
        guard SessionEpoch.shared.isCurrent(epoch),
              let store = FileProviderContextStore.shared(),
              let org = session.decodeOrgSnapshot(),
              let context = FileProviderContext(orgId: session.orgId, jsonApiBaseURL: org.jsonApiBaseUrl)
        else { return }
        store.save(context)
        do {
            try await NSFileProviderManager.add(self.makeDomain())
        } catch {
            Self.logger.error("Files location not registered: \(error.localizedDescription, privacy: .public)")
        }
        if SessionEpoch.shared.isCurrent(epoch) == false {
            await self.clear()
        }
    }

    /// Removes the published session and the Files location, including the
    /// copies of downloaded files the system keeps for it.
    static func clear() async {
        FileProviderContextStore.shared()?.clear()
        do {
            try await NSFileProviderManager.remove(self.makeDomain())
        } catch {
            self.logger.debug("Files location not removed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
