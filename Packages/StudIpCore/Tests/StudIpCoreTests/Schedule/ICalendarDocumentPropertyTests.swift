// ICalendarDocumentPropertyTests.swift
// StudIpCoreTests / Schedule
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// RFC 5545 rules for the snapshot export, checked on random events with
// hostile titles, ids and rooms (no DTSTAMP, UID unescaped,
// no line folding). A tiny reader in this file unfolds and unescapes the
// document again; what comes back must be exactly what went in.

@testable import StudIpCore
import XCTest

final class ICalendarDocumentPropertyTests: StudIpTestCase {
    private static let generatedAt = Date(timeIntervalSince1970: 1_790_000_000)

    // MARK: - Properties

    func test_property_everyPhysicalLineFitsSeventyFiveOctets_andUsesCrlf() {
        self.forAll(cases: 60) { rng, label in
            let ics = self.document(for: self.randomEvents(using: &rng))

            XCTAssertTrue(ics.hasSuffix("\r\n"), label)
            // No bare CR or LF anywhere: every line break is CRLF.
            let scalars = Array(ics.unicodeScalars)
            for (i, c) in scalars.enumerated() {
                if c == "\r" { XCTAssertEqual(scalars[safe: i + 1], "\n", label) }
                if c == "\n" { XCTAssertEqual(scalars[safe: i - 1], "\r", label) }
            }
            for line in ics.components(separatedBy: "\r\n") {
                XCTAssertLessThanOrEqual(line.utf8.count, ICalendarDocument.maxLineOctets, "\(label): \(line)")
                XCTAssertFalse(
                    line.unicodeScalars.contains { $0.value < 0x20 && $0 != "\t" || $0.value == 0x7F },
                    "\(label): control character in \(line.debugDescription)"
                )
            }
        }
    }

    func test_property_everyEventHasOneOfEachRequiredProperty() {
        self.forAll(cases: 60) { rng, label in
            let events = self.randomEvents(using: &rng)
            let parsed = ICalendarReader.events(in: self.document(for: events))

            XCTAssertEqual(parsed.count, events.count, label)
            for properties in parsed {
                for name in ["UID", "DTSTAMP", "DTSTART", "DTEND", "SUMMARY"] {
                    XCTAssertEqual(properties.filter { $0.name == name }.count, 1, "\(label): \(name)")
                }
                let stamp = properties.first { $0.name == "DTSTAMP" }?.value ?? ""
                XCTAssertNotNil(stamp.range(of: #"^\d{8}T\d{6}Z$"#, options: .regularExpression), label)
            }
        }
    }

    func test_property_textValuesSurviveTheRoundTrip() {
        self.forAll(cases: 60) { rng, label in
            let events = self.randomEvents(using: &rng)
            let parsed = ICalendarReader.events(in: self.document(for: events))
            guard parsed.count == events.count else {
                return XCTFail("\(label): \(parsed.count) of \(events.count) events")
            }
            for (event, properties) in zip(events, parsed) {
                let value = { (name: String) in properties.first { $0.name == name }.map(\.value) }
                XCTAssertEqual(
                    value("UID").map(ICalendarReader.unescape),
                    "\(Self.expectedText(event.id))@studapp2",
                    label
                )
                XCTAssertEqual(
                    value("SUMMARY").map(ICalendarReader.unescape),
                    Self.expectedText(EventTitleCleaner.clean(event.title)),
                    label
                )
                if let location = event.location, location.isEmpty == false {
                    XCTAssertEqual(value("LOCATION").map(ICalendarReader.unescape), Self.expectedText(location), label)
                }
            }
        }
    }

    func test_property_distinctIdsGiveDistinctUids() {
        self.forAll(cases: 40) { rng, label in
            let events = self.randomEvents(using: &rng)
            let uids = ICalendarReader.events(in: self.document(for: events))
                .compactMap { $0.first { $0.name == "UID" }?.value }
            XCTAssertEqual(Set(uids).count, Set(events.map(\.id)).count, label)
        }
    }

    // MARK: - Examples

    func test_fold_neverSplitsAMultiByteCharacter() {
        let line = "SUMMARY:" + String(repeating: "ä", count: 60) + String(repeating: "🎓", count: 10)
        let folded = ICalendarDocument.fold(line)

        for physical in folded.components(separatedBy: "\r\n") {
            XCTAssertLessThanOrEqual(physical.utf8.count, 75)
            XCTAssertNotNil(String(data: Data(physical.utf8), encoding: .utf8))
        }
        XCTAssertEqual(folded.replacingOccurrences(of: "\r\n ", with: ""), line)
    }

    func test_shortLinesAreNotFolded() {
        XCTAssertEqual(ICalendarDocument.fold("SUMMARY:kurz"), "SUMMARY:kurz")
    }

    // MARK: - Helpers

    private func document(for events: [Event]) -> String {
        ICalendarDocument.build(events: events, generatedAt: Self.generatedAt)
    }

    /// What a TEXT value must read back as: line breaks become one newline,
    /// other control characters (not allowed in TEXT) are gone.
    private static func expectedText(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return String(String.UnicodeScalarView(normalized.unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t" || (scalar.value >= 0x20 && scalar.value != 0x7F)
        }))
    }

    private func randomEvents(using rng: inout SeededGenerator) -> [Event] {
        (0 ..< Int.random(in: 0 ... 6, using: &rng)).map { index in
            let start = Date(timeIntervalSince1970: Double(Int.random(
                in: 1_700_000_000 ... 1_900_000_000,
                using: &rng
            )))
            return Event(
                id: "\(self.randomText(using: &rng, maxLength: 20))#\(index)",
                orgId: "org",
                title: self.randomText(using: &rng, maxLength: 200),
                location: rng.chance(0.7) ? self.randomText(using: &rng, maxLength: 120) : nil,
                start: start,
                end: start.addingTimeInterval(5_400),
                mkdate: start,
                chdate: start
            )
        }
    }

    private func randomText(using rng: inout SeededGenerator, maxLength: Int) -> String {
        let pieces = [
            "a", "Z", " ", "ä", "ß", "€", "🎓", "👩‍💻", "漢", ";", ",", "\\", ":", "\"", "\n", "\r\n", "\r", "\t",
            "\u{0}", "\u{7}", "\u{1B}", "\u{7F}", "MASS26.774 ", "Vorlesung: ", "\\n", "\\;"
        ]
        var text = ""
        for _ in 0 ..< Int.random(in: 0 ... maxLength, using: &rng) {
            text += rng.pick(pieces)
        }
        return text
    }
}

/// Minimal RFC 5545 reader for the round-trip property: unfolds, splits
/// the name at the first `:` and collects the properties of each VEVENT.
private enum ICalendarReader {
    struct Property {
        let name: String
        let value: String
    }

    static func events(in ics: String) -> [[Property]] {
        let unfolded = ics.replacingOccurrences(of: "\r\n ", with: "")
        var events: [[Property]] = []
        var current: [Property]?
        for line in unfolded.components(separatedBy: "\r\n") where line.isEmpty == false {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let property = Property(name: String(line[..<colon]), value: String(line[line.index(after: colon)...]))
            switch (property.name, property.value) {
            case ("BEGIN", "VEVENT"): current = []
            case ("END", "VEVENT"):
                if let finished = current { events.append(finished) }
                current = nil
            default: current?.append(property)
            }
        }
        return events
    }

    static func unescape(_ value: String) -> String {
        var result = ""
        var escaping = false
        for character in value {
            if escaping {
                result.append(character == "n" || character == "N" ? "\n" : character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
