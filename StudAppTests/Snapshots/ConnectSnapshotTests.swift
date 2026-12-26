//
//  ConnectSnapshotTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpUI
import SwiftUI
import XCTest

/// Reference renders of the connect screen: the address step with a notice,
/// a site without the connection and the offer to ask for it, the
/// confirmation with a pairing code, a refused code, and the account after
/// connecting. The host is what the person checks, so it has to stay legible
/// at every size.
@MainActor
final class ConnectSnapshotTests: XCTestCase {
    func testAddressAfterDeviceRemoval() {
        assertSnapshotMatrix("connect_address") {
            NavigationStack {
                InstanceConnectView(
                    step: .address,
                    addressText: .constant("studip.example.org"),
                    message: nil,
                    notice: .deviceRemoved
                )
            }
        }
    }

    func testSiteWithoutConnection() {
        assertSnapshotMatrix("connect_request") {
            NavigationStack {
                InstanceConnectView(
                    step: .address,
                    addressText: .constant("studip.example.org"),
                    message: .notAvailable,
                    notice: nil,
                    connectionRequest: ConnectionRequest.mailtoURL(for: .preview)
                )
            }
        }
    }

    func testConfirmWithCode() {
        assertSnapshotMatrix("connect_confirm") {
            NavigationStack {
                InstanceConnectView(
                    step: .confirm(.preview(code: true)),
                    addressText: .constant(""),
                    message: nil,
                    notice: nil
                )
            }
        }
    }

    /// The end of the host names who runs the site; it has to stay on screen.
    func testConfirmWithLongHost() {
        assertSnapshotMatrix("connect_confirm_long_host") {
            NavigationStack {
                InstanceConnectView(
                    step: .confirm(.preview(code: true, address: .previewLong)),
                    addressText: .constant(""),
                    message: nil,
                    notice: nil
                )
            }
        }
    }

    func testRejectedCode() {
        assertSnapshotMatrix("connect_code_rejected") {
            NavigationStack {
                InstanceConnectView(
                    step: .confirm(.preview(code: false)),
                    addressText: .constant(""),
                    message: .codeRejected,
                    notice: nil
                )
            }
        }
    }

    func testConnected() {
        assertSnapshotMatrix("connect_done") {
            NavigationStack {
                InstanceConnectView(
                    step: .connected(.preview(code: false), userName: "Test Autor"),
                    addressText: .constant(""),
                    message: nil,
                    notice: nil
                )
            }
        }
    }
}
