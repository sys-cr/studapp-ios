//
//  DeviceIdentity.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  How this device appears in the device list of the Stud.IP profile: a
//  random id per site, a display name and the platform. The id stays the
//  same across reconnects, so connecting again replaces the old entry
//  instead of adding one.
//

import Foundation

/// The device data sent when connecting.
public struct DeviceIdentity: Equatable, Sendable {
    /// Longest name the instance accepts.
    public static let maxNameLength = 64
    /// Platform value of this app.
    public static let platform = "ios"

    /// Lower-case UUID, one per site.
    public let deviceId: String
    /// Display name, e.g. the model name `iPhone`.
    public let name: String

    /// Creates the identity; the name is cleaned of control characters and
    /// cut to ``maxNameLength``, an empty one becomes `iPhone`.
    public init(deviceId: String, name: String) {
        self.deviceId = deviceId.lowercased()
        let cleaned = name.unicodeScalars
            .map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // The instance counts code points, not characters.
        let limited = String(String.UnicodeScalarView(cleaned.unicodeScalars.prefix(Self.maxNameLength)))
        self.name = limited.isEmpty ? "iPhone" : limited
    }
}
