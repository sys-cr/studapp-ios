//
//  ChatSnapshotTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import StudIpUI
import SwiftUI
import XCTest

/// Reference renders of the chat, from the same sample scenes the previews
/// use, so a reviewed preview and a compared image never drift apart. The
/// scenes carry their own fixed timestamps.
@MainActor
final class ChatSnapshotTests: XCTestCase {
    func testChannel() {
        assertSnapshotMatrix("blubber_channel") {
            BlubberSampleScenes.channel()
        }
    }

    func testList() {
        assertSnapshotMatrix("blubber_list") {
            BlubberSampleScenes.list()
        }
    }
}
