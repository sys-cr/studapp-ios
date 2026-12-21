//
//  PairingCode.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The short-lived pairing code a person creates on the "Stud.App
//  connection" page of their Stud.IP profile: 26 characters of Crockford
//  Base32 (130 random bits), valid for five minutes and once.
//

import Foundation

/// A well-formed pairing code, normalised to upper case.
///
/// The code signs a device in without a browser, so it is never logged or
/// persisted: `description` does not reveal it, and the value is only read
/// when the code is redeemed at the token endpoint.
public struct PairingCode: Hashable, Sendable, CustomStringConvertible {
    /// Number of characters of a code.
    public static let length = 26

    /// Crockford Base32 without `I`, `L`, `O` and `U`.
    private static let alphabet = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ".utf8)

    /// The upper-case code, for the pairing grant only.
    public let value: String

    /// Accepts exactly 26 characters of the alphabet in either case; any
    /// other character – including `I`, `L`, `O`, `U`, `-` and spaces – makes
    /// the code invalid.
    public init?(_ raw: String) {
        let bytes = Array(raw.utf8)
        guard bytes.count == Self.length else { return nil }
        let upper = bytes.map { $0 >= 0x61 && $0 <= 0x7A ? $0 - 0x20 : $0 }
        guard upper.allSatisfy(Self.alphabet.contains), let value = String(bytes: upper, encoding: .ascii)
        else { return nil }
        self.value = value
    }

    /// Never the code itself – it must not reach a log.
    public var description: String {
        "PairingCode(redacted)"
    }
}
