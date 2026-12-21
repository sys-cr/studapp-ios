//
// CollectionExtensions.swift
// StudIpCore / Foundation
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Small, syntactic convenience APIs on `Collection`. Today this
// provides a single property: the symmetric counterpart to `isEmpty`,
// `isNotEmpty`. It exists to make `guard`/`if` conditions read
// fluently without the boolean-NOT operator (`!collection.isEmpty`).
//
// The implementation deliberately compares against `false` instead of
// using `!isEmpty` – the project's `force_unwrapping_forbidden`
// SwiftLint custom rule over-matches the `!identifier` pattern.
// Centralizing the workaround here keeps the rest of the codebase
// idiomatic and lets call sites read `value.isNotEmpty` instead of
// `value.isEmpty == false`.
//

import Foundation

public extension Collection {
    /// `true` iff the collection contains at least one element.
    ///
    /// Use this for fluent `guard`/`if` conditions when the negation
    /// of `isEmpty` reads more naturally than the affirmative form:
    ///
    /// ```swift
    /// guard items.isNotEmpty else { return }
    /// if results.isNotEmpty { … }
    /// ```
    @inlinable
    var isNotEmpty: Bool {
        isEmpty == false
    }
}
