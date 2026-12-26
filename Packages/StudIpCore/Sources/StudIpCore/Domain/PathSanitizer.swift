//
// PathSanitizer.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Path-traversal protection for Stud.IP folder / FileRef names.
//
// Background: Stud.IP returns folder and file names as plain strings.
// The app writes them into local filesystem paths (app support dir,
// FileProvider domain) and into URLs (download links) – both an attack
// surface for path traversal (`name = "../../../etc/passwd"`).
//
// We sanitize at the domain boundary: every `Folder.name` and every
// `FileRef.name` runs through PathSanitizer/sanitizeName(_:) before
// persistence. This guarantees that no path separator or traversal
// sequence ends up in file names.
//

import Foundation

/// Sanitizes server-supplied file and folder names for safe local use.
public enum PathSanitizer {
    /// Longest name in UTF-8 bytes that APFS and most filesystems accept.
    public static let maxNameBytes = 255

    /// Sanitizes a folder/file name for local use.
    ///
    /// Rules (in this order):
    /// 1. Null bytes are removed – defensive against C-string API
    /// truncation – and so are the marks that change the reading direction:
    /// they make `gpj.exe` read as `exe.jpg`. Every other control character
    /// and line break becomes `_`.
    /// 2. Double-dot sequences (`..`) are replaced with `_` – protects
    /// against path traversal even when later components combine the
    /// output into a path (FileProvider, universal links).
    /// 3. Path separators (`/\`) are replaced with `_`.
    /// 4. Leading/trailing whitespace + dots are removed (Windows
    /// filesystem compatibility, familiar-looking display name).
    /// 5. Names over ``maxNameBytes`` UTF-8 bytes are shortened, keeping
    /// the extension and never splitting a character – the filesystem
    /// would otherwise refuse to create the file at all.
    /// 6. An empty-string result becomes `"unnamed"` (defensive fallback);
    /// `.` and `..` can therefore never come back.
    ///
    /// The result is deterministic and idempotent (sanitizing the output
    /// yields the same output).
    public static func sanitizeName(_ raw: String) -> String {
        // 1./2./3. What disappears goes first: dropped between two dots, it
        // would otherwise leave a new `..` behind.
        var cleaned = String(String.UnicodeScalarView(raw.unicodeScalars.compactMap(self.visible)))
            .replacingOccurrences(of: "..", with: "_")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")

        // 4. Trim leading/trailing whitespace + dots.
        cleaned = cleaned.trimmingCharacters(in: self.trimCharacters)

        // 5. Byte limit.
        cleaned = self.truncated(cleaned)

        // 6. Empty string → defensive default.
        return cleaned.isEmpty ? "unnamed" : cleaned
    }

    /// `scalar` as it may stand in a name: `nil` for null bytes and direction
    /// marks, `_` for every other control character and line break.
    private static func visible(_ scalar: Unicode.Scalar) -> Unicode.Scalar? {
        if scalar.value == 0 || scalar.properties.isBidiControl { return nil }
        switch scalar.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: return "_"
        default: return scalar
        }
    }

    private static let trimCharacters = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))

    /// Longest extension (dot included) that survives shortening; anything
    /// longer is no extension but part of the name.
    private static let maxExtensionBytes = 32

    /// `name` cut to ``maxNameBytes`` UTF-8 bytes at a character boundary,
    /// with the extension kept. The cut base loses trailing dots and blanks
    /// so the result neither ends in a way step 4 would trim nor forms a
    /// new `..` with the extension – both would break idempotence.
    private static func truncated(_ name: String) -> String {
        guard name.utf8.count > self.maxNameBytes else { return name }
        var base = Substring(name)
        var ext = Substring("")
        if let dot = name.lastIndex(of: "."), dot != name.startIndex,
           name[dot...].utf8.count <= self.maxExtensionBytes {
            base = name[..<dot]
            ext = name[dot...]
        }
        let budget = self.maxNameBytes - ext.utf8.count
        var kept = ""
        var bytes = 0
        for character in base {
            let width = character.utf8.count
            guard bytes + width <= budget else { break }
            kept.append(character)
            bytes += width
        }
        kept = kept.trimmingCharacters(in: self.trimCharacters)
        return kept.isEmpty ? "" : kept + ext
    }
}
