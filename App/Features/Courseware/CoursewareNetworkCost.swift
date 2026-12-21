//
//  CoursewareNetworkCost.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Whether the current network is metered (cellular, personal hotspot or
//  Low Data Mode). Large Courseware files ask before they load there.
//

import Foundation
import Network
import StudIpCore

/// Watches the network path once started; reads are cheap and synchronous.
final class CoursewareNetworkCost: @unchecked Sendable {
    static let shared = CoursewareNetworkCost()

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var expensive = false
    private var started = false

    /// `true` on a metered or constrained path.
    var isExpensive: Bool {
        self.startIfNeeded()
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.expensive || self.monitor.currentPath.isExpensive || self.monitor.currentPath.isConstrained
    }

    private func startIfNeeded() {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.started == false else { return }
        self.started = true
        self.monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self.expensive = path.isExpensive || path.isConstrained
            self.lock.unlock()
        }
        self.monitor.start(queue: DispatchQueue(label: "de.studapp2.open.courseware.network"))
    }

    /// Whether a file of `bytes` should ask before it loads.
    func needsConfirmation(forBytes bytes: Int64) -> Bool {
        bytes >= CoursewareLimits.confirmOnCellularBytes && self.isExpensive
    }
}
