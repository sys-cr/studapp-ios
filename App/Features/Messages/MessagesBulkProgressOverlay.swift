//
//  MessagesBulkProgressOverlay.swift
//  App / Features / Messages
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Progress overlay while a large selection of messages is marked as read.
//  It counts the finished requests ("12 von 37 als gelesen markiert …"), the
//  same wording the Android app shows, so a long run does not look stuck.
//

import StudIpUI
import SwiftUI

/// Overlay with the count of messages already marked as read.
struct MessagesBulkProgressOverlay: View {
    let progress: MessagesViewModel.BulkProgress

    var body: some View {
        StudAppBulkProgressOverlay(
            title: "feat.messages.bulk.progress \(self.progress.completed) \(self.progress.total)",
            progress: self.progress.fraction
        )
    }
}
