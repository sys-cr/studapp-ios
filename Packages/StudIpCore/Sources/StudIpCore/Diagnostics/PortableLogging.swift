//
// PortableLogging.swift
// StudIpCore / Diagnostics
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Stand-ins for the `OSLog` types this package uses, compiled only where
// `OSLog` does not exist (Linux CI). They accept the same call shapes –
// including `privacy:` interpolation – and discard every message, so no
// value can leak through a platform without privacy-aware logging.
// Apple platforms keep the real unified logging and signposts.
//

#if !canImport(OSLog)

    import Foundation

    /// Privacy marker accepted by log interpolations; ignored here. Mirrors
    /// the shapes of `OSLogPrivacy`, including the masked variants.
    struct LogPrivacy {
        enum Mask {
            case hash
            case none
        }

        static let `public` = LogPrivacy()
        static let `private` = LogPrivacy()
        static let sensitive = LogPrivacy()
        static let auto = LogPrivacy()

        static func `private`(mask _: Mask) -> LogPrivacy {
            LogPrivacy()
        }

        static func sensitive(mask _: Mask) -> LogPrivacy {
            LogPrivacy()
        }
    }

    /// A log message built from string interpolation.
    struct LogMessage: ExpressibleByStringInterpolation {
        struct StringInterpolation: StringInterpolationProtocol {
            init(literalCapacity _: Int, interpolationCount _: Int) {}

            mutating func appendLiteral(_: String) {}

            mutating func appendInterpolation(_: @autoclosure () -> Any, privacy _: LogPrivacy = .auto) {}
        }

        init(stringLiteral _: String) {}

        init(stringInterpolation _: StringInterpolation) {}
    }

    /// Discarding counterpart of `os.Logger`.
    struct Logger {
        init(subsystem _: String, category _: String) {}

        func trace(_: LogMessage) {}
        func debug(_: LogMessage) {}
        func info(_: LogMessage) {}
        func notice(_: LogMessage) {}
        func warning(_: LogMessage) {}
        func error(_: LogMessage) {}
        func critical(_: LogMessage) {}
        func fault(_: LogMessage) {}
    }

    /// Identifier of a signpost interval.
    struct OSSignpostID {}

    /// State handed from a signpost interval's begin to its end.
    struct OSSignpostIntervalState {}

    /// Discarding counterpart of `OSSignposter`.
    struct OSSignposter {
        init(subsystem _: String, category _: String) {}

        func makeSignpostID() -> OSSignpostID {
            OSSignpostID()
        }

        func emitEvent(_: StaticString, _: LogMessage) {}

        func beginInterval(_: StaticString, id _: OSSignpostID, _: LogMessage) -> OSSignpostIntervalState {
            OSSignpostIntervalState()
        }

        func endInterval(_: StaticString, _: OSSignpostIntervalState, _: LogMessage) {}
    }

#endif
