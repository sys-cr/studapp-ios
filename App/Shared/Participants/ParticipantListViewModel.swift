//
//  ParticipantListViewModel.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the lecturer participant roster (read) + CSV export.
//  Loads the course members via ``LecturerCommunicationRepository``.
//

import Foundation
import Observation
import OSLog
import StudIpCore

/// View model for ``ParticipantListView``. `Identifiable` (object identity)
/// so the host can drive `.sheet(item:)`.
@Observable
@MainActor
final class ParticipantListViewModel: Identifiable {
    nonisolated var id: ObjectIdentifier {
        ObjectIdentifier(self)
    }

    enum State: Equatable {
        case loading
        case loaded([CourseMember])
        case error(messageKey: String)
    }

    private(set) var state: State = .loading

    let courseTitle: String
    private let courseId: String
    private let orgId: String
    private let repository: (any LecturerCommunicationRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses.participants"
    )

    /// Production init.
    init(
        courseId: String,
        courseTitle: String,
        orgId: String,
        repository: any LecturerCommunicationRepository
    ) {
        self.courseId = courseId
        self.courseTitle = courseTitle
        self.orgId = orgId
        self.repository = repository
    }

    /// Preview init – `load()` is a no-op; seed `state` directly.
    init(courseTitle: String = "Vorschau", state: State = .loading) {
        self.courseId = "preview"
        self.courseTitle = courseTitle
        self.orgId = "preview"
        self.repository = nil
        self.state = state
    }

    func load() async {
        guard let repository else { return }
        self.state = .loading
        do {
            let members = try await repository.courseMembers(courseId: self.courseId, orgId: self.orgId)
            self.state = .loaded(members)
        } catch is CancellationError {
            // View went away – leave state as-is.
        } catch {
            Self.logger.error("participant load failed: \(String(describing: error), privacy: .private(mask: .hash))")
            self.state = .error(messageKey: "feat.courses.participants.error.message")
        }
    }

    /// Builds an RFC-4180 CSV (name, role, e-mail with a header row, in the
    /// app's language). Returns
    /// `nil` when there is nothing to export. E-mail is server-side
    /// privacy-gated (empty when the member hid it).
    func csvText() -> String? {
        guard case let .loaded(members) = self.state, members.isEmpty == false else { return nil }
        let header = [
            String(localized: "feat.courses.participants.csv.name"),
            String(localized: "feat.courses.participants.csv.role"),
            String(localized: "feat.courses.participants.csv.email")
        ]
        let rows = members.map {
            [$0.name, String(localized: String.LocalizationValue($0.roleLabelKey)), $0.email ?? ""]
        }
        return ([header] + rows)
            .map { $0.map(Self.csvField).joined(separator: ",") }
            .joined(separator: "\r\n")
    }

    /// Writes the CSV to a temp file for sharing. Returns `nil` on failure.
    /// The byte order mark tells spreadsheets that the text is UTF-8.
    func csvFileURL() -> URL? {
        guard let text = self.csvText() else { return nil }
        return try? TemporaryExport.write(Data("\u{FEFF}\(text)".utf8), filename: "participants.csv")
    }

    /// RFC-4180 field escaping + CSV-injection defense. Server-controlled
    /// member names are untrusted: a value starting with `= + - @` or a
    /// control char would execute as a formula in Excel/Numbers, so we prefix
    /// a `'` neutralizer. Then quote-wrap when it contains a comma/quote/newline.
    private static func csvField(_ value: String) -> String {
        // Looked at as scalars: CR and LF in a row are one `Character`,
        // equal to neither of the two.
        var v = value
        if let first = v.unicodeScalars.first, "=+-@\t\r\n".unicodeScalars.contains(first) {
            v = "'" + v
        }
        if v.unicodeScalars.contains(where: { ",\"\r\n".unicodeScalars.contains($0) }) {
            return "\"\(v.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return v
    }
}
