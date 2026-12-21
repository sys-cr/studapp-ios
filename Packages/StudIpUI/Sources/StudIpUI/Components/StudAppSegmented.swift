//
//  StudAppSegmented.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Segmented two-or-three-option toggle, shared across every SubBar
//  slot (Schedule Tag/Woche + Mein Kalender/Stundenplan, Messages
//  Inbox/Sent, etc.). Wraps SwiftUI's native segmented `Picker` so the
//  chrome adapts to Dark Mode for free; the wrapper just locks down
//  one consistent API shape across the codebase. Part of the unified
//  SubBar vocabulary (see the design-unification concept).
//

import SwiftUI

/// Segmented control with a value-typed selection.
///
/// Usage:
/// ```swift
/// enum ScheduleMode: Hashable { case day, week }
/// @State private var mode: ScheduleMode = .day
///
/// StudAppSegmented(
///     selection: $mode,
///     options: [.day, .week],
///     label: { mode in
///         switch mode {
///         case .day: "schedule.mode.day"
///         case .week: "schedule.mode.week"
///         }
///     }
/// )
/// ```
public struct StudAppSegmented<Value: Hashable>: View {
    @Binding private var selection: Value
    private let options: [Value]
    private let label: (Value) -> LocalizedStringKey

    /// Creates the control bound to `selection` over `options`, labelled by `label`.
    public init(
        selection: Binding<Value>,
        options: [Value],
        label: @escaping (Value) -> LocalizedStringKey
    ) {
        self._selection = selection
        self.options = options
        self.label = label
    }

    /// A segmented picker over the options.
    public var body: some View {
        Picker("", selection: self.$selection) {
            ForEach(self.options, id: \.self) { option in
                Text(self.label(option)).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

#if DEBUG

    private enum PreviewMode: Hashable { case day, week, month }

    private struct StudAppSegmentedPreviewHost: View {
        @State private var mode: PreviewMode = .day

        var body: some View {
            VStack(spacing: Spacing.l) {
                StudAppSegmented(
                    selection: self.$mode,
                    options: [.day, .week],
                    label: { mode in
                        switch mode {
                        case .day: "Tag"
                        case .week: "Woche"
                        case .month: "Monat"
                        }
                    }
                )
                .frame(maxWidth: 220)

                StudAppSegmented(
                    selection: self.$mode,
                    options: [.day, .week, .month],
                    label: { mode in
                        switch mode {
                        case .day: "Tag"
                        case .week: "Woche"
                        case .month: "Monat"
                        }
                    }
                )

                Text(verbatim: "Aktuelle Auswahl: \(self.mode)")
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .padding()
        }
    }

    #Preview("Light") {
        StudAppSegmentedPreviewHost()
    }

    #Preview("Dark") {
        StudAppSegmentedPreviewHost()
            .background(StudAppColor.background)
            .preferredColorScheme(.dark)
    }

#endif
