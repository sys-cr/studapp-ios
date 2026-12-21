//
//  StoreRecoveryView.swift
//  App
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Full-screen state shown when the local database could not be opened
//  (corrupt file, failed migration). The only way forward is to delete the
//  local data and sign in again; an empty UI would look like a sign-out.
//

import Observation
import OSLog
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Drives the recovery: recreate the store, then run the regular
/// "delete all local data" teardown that routes back to login.
@MainActor
@Observable
final class StoreRecoveryModel {
    enum Phase: Equatable {
        case idle
        case recovering
        case failed
    }

    private(set) var phase: Phase = .idle

    private let persistence: PersistenceController
    private let completeReset: @MainActor () async -> Void

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "store-recovery")

    /// - Parameters:
    ///   - persistence: The stack whose store failed to load.
    ///   - completeReset: Clears the remaining local state and routes to login.
    init(persistence: PersistenceController, completeReset: @escaping @MainActor () async -> Void) {
        self.persistence = persistence
        self.completeReset = completeReset
    }

    func recover() async {
        guard self.phase != .recovering else { return }
        self.phase = .recovering
        do {
            try self.persistence.recreateStore()
        } catch {
            Self.logger.error("Store recreation failed: \(String(describing: error), privacy: .private(mask: .hash))")
            self.phase = .failed
            return
        }
        await self.completeReset()
        self.phase = .idle
    }
}

struct StoreRecoveryView: View {
    let model: StoreRecoveryModel

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .studAppSymbolFont(size: 48, weight: .semibold, relativeTo: .largeTitle)
                    .foregroundStyle(StudAppColor.dangerOnSurface)
                    .accessibilityHidden(true)

                VStack(spacing: Spacing.s) {
                    Text("app.store_recovery.title")
                        .font(StudAppFont.title3)
                        .accessibilityAddTraits(.isHeader)
                    Text("app.store_recovery.message")
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                .multilineTextAlignment(.center)

                StudAppPrimaryButton(
                    "app.store_recovery.action",
                    icon: "trash",
                    isLoading: self.model.phase == .recovering
                ) {
                    await self.model.recover()
                }

                if self.model.phase == .failed {
                    Label("app.store_recovery.failed", systemImage: "exclamationmark.triangle.fill")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.dangerOnSurface)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, Spacing.xl)
            .padding(.vertical, Spacing.xxl)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(.systemBackground).ignoresSafeArea())
    }
}

#Preview("Store unavailable") {
    StoreRecoveryView(
        model: StoreRecoveryModel(persistence: PersistenceController(inMemory: true), completeReset: {})
    )
}
