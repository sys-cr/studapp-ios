//
//  SupportEmailSanitizer.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Validation gate for the institution support address carried on the org
//  record before it is turned into a `mailto:` URL.
//

import Foundation

/// Validates the maintainer-curated institution support address.
///
/// The address is remote input: it arrives with the organization record, so it is
/// untrusted at the edge. It ends up inside a `mailto:` URL, where a control
/// character or an embedded `?`/`&` would let the record inject extra header
/// fields (a second recipient, a `bcc`, a prepared body) into the composer.
/// Anything not matching a plain `local@domain.tld` address is therefore
/// dropped whole rather than escaped – an institution with an unusable address
/// simply shows no support row.
public enum SupportEmailSanitizer {
    /// Returns the trimmed address, or `nil` if it is absent or not a plain
    /// `local@domain.tld` address.
    public static func sanitized(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.count <= 254,
              trimmed.rangeOfCharacter(from: .disallowed) == nil
        else { return nil }

        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return nil }

        // The domain needs at least one dot with labels on both sides, so a
        // bare host ("localhost") or a trailing dot cannot pass.
        let domain = parts[1]
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }), labels.last!.count >= 2 else {
            return nil
        }
        return trimmed
    }
}

private extension CharacterSet {
    /// Whitespace, control characters and the URL-structural characters that
    /// would break out of the `mailto:` path into its query.
    static let disallowed: CharacterSet = {
        var set = CharacterSet.whitespacesAndNewlines
        set.formUnion(.controlCharacters)
        set.formUnion(CharacterSet(charactersIn: "?&#/\\<>,;:\"'()[]{}%"))
        return set
    }()
}
