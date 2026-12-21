//
//  Hyphenation.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Line breaking with language-correct hyphenation for narrow containers.
//
//  Soft hyphens (U+00AD) are not used: once a string contains one, the text
//  engine hyphenates with its own break choices ("Softwa-re"), and with Lato
//  it misplaces the break. Lines are therefore laid out here against a
//  measured width and handed to `Text` with explicit line breaks.
//

import CoreFoundation
import Foundation

/// Splits text into lines that fit a width, hyphenating long words at
/// syllable boundaries.
///
/// Use the result only for display; accessibility labels keep the
/// original string.
public enum Hyphenation {
    /// Minimum letters on either side of a hyphenation point.
    public static let minimumFragmentLength = 3

    /// Lays `text` out into lines no wider than `maxWidth`.
    ///
    /// Words move to the next line whole when they fit there; only a word
    /// wider than a full line is split, at the last syllable boundary (or
    /// existing hyphen) that still fits, with a "-" appended. When no such
    /// boundary fits, the word is split after the last character that fits,
    /// still with a "-", so a word never breaks without a visible hyphen.
    ///
    /// - Parameters:
    ///   - text: Display text.
    ///   - maxWidth: Available line width, in the unit `measure` returns.
    ///   - locale: Preferred hyphenation language.
    ///   - fallback: Used when `locale` has no hyphenation dictionary.
    ///   - measure: Rendered width of a single-line string.
    /// - Returns: The lines, without trailing line breaks.
    public static func lines(
        of text: String,
        maxWidth: CGFloat,
        locale: Locale = .current,
        fallback: Locale? = Locale(identifier: "de"),
        measure: (String) -> CGFloat
    ) -> [String] {
        let cfLocale = self.hyphenationLocale(preferred: locale, fallback: fallback)
        return withoutActuallyEscaping(measure) { measure in
            var layout = LineLayout(maxWidth: maxWidth, measure: measure)
            for word in text.split(separator: " ").map(String.init) {
                layout.append(word, breaks: self.breakPoints(in: word, locale: cfLocale))
            }
            return layout.finish()
        }
    }

    /// Ascending positions where `word` may be split: after an existing
    /// hyphen, and at syllable boundaries when `locale` supports hyphenation.
    static func breakPoints(in word: String, locale: CFLocale?) -> [String.Index] {
        var points = word.indices.filter { index in
            index > word.startIndex && word[word.index(before: index)] == "-"
        }
        if let locale {
            points += self.syllableBreaks(in: word, locale: locale)
        }
        return Array(Set(points)).sorted()
    }

    /// First of `preferred` / `fallback` with hyphenation support.
    private static func hyphenationLocale(preferred: Locale, fallback: Locale?) -> CFLocale? {
        for candidate in [preferred, fallback].compactMap(\.self) {
            let cfLocale = candidate as CFLocale
            if CFStringIsHyphenationAvailableForLocale(cfLocale) {
                return cfLocale
            }
        }
        return nil
    }

    /// Syllable boundaries that leave at least ``minimumFragmentLength``
    /// letters between two breaks and at both word edges.
    private static func syllableBreaks(in word: String, locale: CFLocale) -> [String.Index] {
        let length = (word as NSString).length
        var candidates: [Int] = []
        var index = length
        while true {
            let location = CFStringGetHyphenationLocationBeforeIndex(
                word as CFString,
                index,
                CFRange(location: 0, length: length),
                0,
                locale,
                nil
            )
            guard location != kCFNotFound, location > 0, location < index else { break }
            candidates.append(location)
            index = location
        }
        var accepted: [Int] = []
        for location in candidates.reversed() {
            let previous = accepted.last ?? 0
            if location - previous >= self.minimumFragmentLength,
               length - location >= self.minimumFragmentLength {
                accepted.append(location)
            }
        }
        return accepted.map { String.Index(utf16Offset: $0, in: word) }
    }
}

/// Greedy line filling for ``Hyphenation/lines(of:maxWidth:locale:fallback:measure:)``.
private struct LineLayout {
    let maxWidth: CGFloat
    /// Never outlives the `withoutActuallyEscaping` scope in `lines(of:…)`.
    let measure: (String) -> CGFloat
    private(set) var lines: [String] = []
    private var current = ""

    mutating func append(_ word: String, breaks: [String.Index]) {
        var rest = Substring(word)
        while self.fits(self.joined(rest)) == false {
            if self.current.isEmpty == false {
                // A word that fits a fresh line is moved, not split.
                self.lines.append(self.current)
                self.current = ""
                continue
            }
            guard let split = self.split(rest, breaks: breaks) else { break }
            self.lines.append(split.head)
            rest = split.tail
        }
        self.current = self.joined(rest)
    }

    mutating func finish() -> [String] {
        if self.current.isEmpty == false {
            self.lines.append(self.current)
            self.current = ""
        }
        return self.lines
    }

    private func joined(_ word: Substring) -> String {
        self.current.isEmpty ? String(word) : self.current + " " + word
    }

    private func fits(_ line: String) -> Bool {
        self.measure(line) <= self.maxWidth
    }

    /// Splits `word` at the last syllable break whose head fits a line,
    /// else after the last character that fits.
    private func split(_ word: Substring, breaks: [String.Index]) -> (head: String, tail: Substring)? {
        let inner = breaks.filter { point in
            point > word.startIndex && point < word.endIndex
                && word.distance(from: word.startIndex, to: point) >= Hyphenation.minimumFragmentLength
        }
        // Character fallback keeps at least two letters on each side.
        return self.split(word, at: inner) ?? self.split(word, at: Array(word.indices.dropFirst(2).dropLast(1)))
    }

    /// Last of the ascending `points` whose head (plus hyphen) fits a line.
    private func split(_ word: Substring, at points: [String.Index]) -> (head: String, tail: Substring)? {
        for point in points.reversed() {
            let head = word[..<point]
            let line = head.hasSuffix("-") ? String(head) : String(head) + "-"
            if self.fits(line) {
                return (line, word[point...])
            }
        }
        return nil
    }
}
