//
//  StudAppCourseAvatar.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Course chip – **rounded square** (`Radius.button = 10`) filled from
//  the course palette + up to two initials in white on top. The square
//  shape sets it apart from the round profile avatar in the nav bar.
//  The picture a course set in Stud.IP fills the same square instead.
//
//  No domain-type import (`StudIpCore`-free), like all StudIpUI components –
//  the color choice happens in the caller (feature code) via
//  StudAppColor/color(forCourseID:), since StudIpUI must not know about the
//  `Course` struct (module separation).
//

import SwiftUI

/// Size variants of the course avatar (40 x 40 is the list-row standard).
public enum StudAppCourseAvatarSize: Sendable {
    /// 32 x 32 – sidebar / small context row.
    case small
    /// 40 x 40 – list-row standard.
    case listRow
    /// 44 x 44 – course-detail header.
    case medium
    /// 56 x 56 – empty state / hero position.
    case large

    /// Edge length of the square in points.
    public var dimension: CGFloat {
        switch self {
        case .small: 32
        case .listRow: 40
        case .medium: 44
        case .large: 56
        }
    }

    var cornerRadius: CGFloat {
        // Rounded square instead of circle.
        switch self {
        case .small: 8
        case .listRow: Radius.button // 10 pt
        case .medium: Radius.button // 10 pt
        case .large: Radius.card // 14 pt
        }
    }

    /// Monogram point size at the default content size; scales with
    /// Dynamic Type inside the fixed square.
    var monogramSize: CGFloat {
        switch self {
        case .small: 13
        case .listRow: 16
        case .medium: 17
        case .large: 22
        }
    }
}

/// Rounded-square avatar with background color and monogram.
///
/// Status never via color alone: the monogram is the textual
/// differentiator; the background is additive recognition.
public struct StudAppCourseAvatar: View {
    private let backgroundColor: Color
    private let monogram: String
    private let size: StudAppCourseAvatarSize
    private let image: Image?

    /// - Parameters:
    ///   - backgroundColor: Fill color. The caller typically picks it via
    ///     StudAppColor/color(forCourseID:) from the 7-color palette.
    ///   - monogram: 1–2 characters long. Longer strings are silently truncated.
    ///   - size: Avatar size (default `.listRow` = 40 pt).
    ///   - image: The course's own picture once it is loaded; the monogram
    ///     stands without one.
    public init(
        backgroundColor: Color,
        monogram: String,
        size: StudAppCourseAvatarSize = .listRow,
        image: Image? = nil
    ) {
        self.backgroundColor = backgroundColor
        // Defensive truncation so decoder anomalies cannot break the layout.
        self.monogram = String(monogram.prefix(2)).uppercased()
        self.size = size
        self.image = image
    }

    /// Rounded square showing the picture, or the monogram on the background color.
    public var body: some View {
        if let image {
            image
                .resizable()
                .scaledToFill()
                .frame(width: self.size.dimension, height: self.size.dimension)
                .clipShape(RoundedRectangle(cornerRadius: self.size.cornerRadius, style: .continuous))
                .accessibilityHidden(true)
        } else {
            self.monogramSquare
        }
    }

    private var monogramSquare: some View {
        RoundedRectangle(cornerRadius: self.size.cornerRadius, style: .continuous)
            .fill(self.backgroundColor)
            .frame(width: self.size.dimension, height: self.size.dimension)
            .overlay {
                Text(self.monogram)
                    .studAppSymbolFont(size: self.size.monogramSize, weight: .bold, relativeTo: .body)
                    // The square keeps its size; the initials grow up to a cap
                    // and shrink to fit rather than overflow.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(self.size.dimension * 0.1)
                    .foregroundStyle(Color.white)
                    .accessibilityHidden(true) // The caller supplies the spoken label.
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("Palette") {
    HStack(spacing: Spacing.m) {
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "course-1"),
            monogram: "I1"
        )
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "course-2"),
            monogram: "LA"
        )
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "course-3"),
            monogram: "SA"
        )
    }
    .padding()
}

#Preview("Sizes") {
    HStack(spacing: Spacing.m) {
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "x"),
            monogram: "S",
            size: .small
        )
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "x"),
            monogram: "M"
        )
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "x"),
            monogram: "LG",
            size: .large
        )
    }
    .padding()
}

#Preview("Picture") {
    StudAppCourseAvatar(
        backgroundColor: StudAppColor.color(forCourseID: "course-1"),
        monogram: "I1",
        image: Image(systemName: "photo.fill")
    )
    .padding()
}

#Preview("Dark") {
    HStack(spacing: Spacing.m) {
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "course-1"),
            monogram: "I1"
        )
        StudAppCourseAvatar(
            backgroundColor: StudAppColor.color(forCourseID: "course-2"),
            monogram: "LA"
        )
    }
    .padding()
    .preferredColorScheme(.dark)
}
