//
//  RecentFilesOverviewView.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Recent files overview.
//
//  Three sections x max. 3 items. Tap on a section header → push
//  the chronological full list (``RecentFilesListView``). Tap on a
//  file row → caller starts the download via ``FileDownloadService``
//  and opens the ``QuickLookPreview`` sheet (wiring in
//  ``RecentFilesScene``).
//
//  Constraints:
//    – Hit targets ≥ 44 pt, VoiceOver labels
//    – Works on 375 pt
//    – All strings via `Localizable.xcstrings`
//    – `is-downloadable == false` blocks the tap (server authority)
//

import StudIpCore
import StudIpUI
import SwiftUI

struct RecentFilesOverviewView: View {
    @Bindable var viewModel: RecentFilesOverviewViewModel

    let onSelectFile: (FileRef) -> Void
    let onSelectSection: (RecentFilesSection) -> Void

    /// Optional close affordance for modal presentations (sheet from
    /// the home cover). Drives the leading slot of the unified nav
    /// bar – same pattern as `AnnouncementsView`, so both sheet roots
    /// look and behave identically. `nil` for hypothetical tab-context
    /// uses where the system back-button would drive navigation.
    var onClose: (() -> Void)?

    var body: some View {
        List {
            self.section(
                .opened,
                titleKey: "feat.files.recent.section.opened.title",
                emptyKey: "feat.files.recent.section.opened.empty",
                items: self.viewModel.state.opened
            )

            self.section(
                .provided,
                titleKey: "feat.files.recent.section.provided.title",
                emptyKey: "feat.files.recent.section.provided.empty",
                items: self.viewModel.state.provided
            )

            self.section(
                .uploadedByMe,
                titleKey: "feat.files.recent.section.uploaded.title",
                emptyKey: self.hasCurrentUser
                    ? "feat.files.recent.section.uploaded.empty"
                    : "feat.files.recent.section.uploaded.no_session",
                items: self.viewModel.state.uploadedByMe
            )

            self.section(
                .personal,
                titleKey: "feat.files.recent.section.personal.title",
                emptyKey: self.hasCurrentUser
                    ? "feat.files.recent.section.personal.empty"
                    : "feat.files.recent.section.uploaded.no_session",
                items: self.viewModel.state.personal
            )
        }
        .listStyle(.insetGrouped)
        // Unified nav bar – same chrome as the
        // announcements sheet root so both sheet entry points from
        // the home cover are visually and behaviourally identical.
        // The system bar is hidden by the modifier; modal callers
        // supply `onClose` so the user has an explicit "Overview"
        // affordance back to the home cover.
        .studAppMainNavBar(
            title: "feat.files.recent.overview.title",
            leading: {
                if let onClose {
                    StudAppBackButton(
                        title: "feat.files.recent.back",
                        a11yLabel: "feat.files.recent.back.a11y",
                        action: onClose
                    )
                }
            }
        )
        .task { await self.viewModel.load() }
        .refreshable { await self.viewModel.load() }
        // No Scan-FAB here – this is a read-only summary of the
        // most-recent files across all courses, not an upload
        // context. The affordance lives in `FolderTreeView`, where
        // the scan lands in the visible folder.
    }

    private var hasCurrentUser: Bool {
        self.viewModel.state.currentUserId != nil
    }

    private func section(
        _ section: RecentFilesSection,
        titleKey: LocalizedStringKey,
        emptyKey: LocalizedStringKey,
        items: [FileRef]
    ) -> some View {
        Section {
            if items.isEmpty {
                Text(emptyKey)
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Spacing.xs)
                    .accessibilityElement(children: .combine)
            } else {
                ForEach(items) { fileRef in
                    Button {
                        self.onSelectFile(fileRef)
                    } label: {
                        RecentFileRow(
                            fileRef: fileRef,
                            section: section,
                            contextTitle: self.viewModel.state.contextTitleByFileId[fileRef.id]
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(fileRef.isDownloadable == false)
                    .fileSaveContextMenu(fileRef)
                }
            }
        } header: {
            Button {
                self.onSelectSection(section)
            } label: {
                HStack(spacing: Spacing.xs) {
                    Text(titleKey)
                        .font(StudAppFont.footnote.weight(.semibold))
                        .foregroundStyle(StudAppColor.textSecondary)
                        .textCase(.uppercase)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: HitTarget.minimum)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("feat.files.recent.section.header.a11y_hint"))
            .accessibilityAddTraits([.isHeader, .isButton])
        }
    }
}

// MARK: - Row

/// File row for the overview **and** the full list – same visual
/// representation so the user recognizes the file. The subtitle
/// adapts to the section: in "recently opened" we show the
/// `lastOpenedAt` stamp, in the others the `mkdate`. Optionally a
/// third subtitle slot (`contextTitle`) can carry the providing
/// course / personal area – used in the overview where files are
/// mixed across courses. In the full list the section header per
/// course takes that role, so it is `nil` there.
struct RecentFileRow: View {
    let fileRef: FileRef
    let section: RecentFilesSection

    /// Context title as a 3rd line (e.g. course title). `nil` hides
    /// the line.
    var contextTitle: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isAccessibilitySize: Bool {
        self.dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        // At accessibility sizes icon and status share a row above the
        // texts, which then have the full width and as many lines as
        // they need.
        StudAppAdaptiveRow {
            // Unified MIME icon. PDF is red everywhere in the app
            // (`doc.richtext.fill`); other bucket-typical colors for
            // images, audio, video, office. The non-downloadable
            // state is communicated by the lock icon on the right
            // (see below), not via the left icon color – that
            // would be a double visual cue with loss of file-type
            // information.
            StudAppFileTypeIcon(mimeType: self.fileRef.mimeType, style: .listRow)
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: self.fileRef.name)
                    .font(StudAppFont.body)
                    .foregroundStyle(.primary)
                    .lineLimit(self.isAccessibilitySize ? nil : 2)

                HStack(spacing: Spacing.xs) {
                    if let stamp = subtitleStamp {
                        StudAppRelativeTimestamp(date: stamp.date, action: stamp.action)
                            .font(StudAppFont.footnote)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .lineLimit(self.isAccessibilitySize ? nil : 1)
                    }
                    Text(verbatim: self.formattedSize(self.fileRef.filesize))
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(self.isAccessibilitySize ? nil : 1)
                }

                if let contextTitle, contextTitle.isEmpty == false {
                    HStack(spacing: 4) {
                        Image(systemName: "tray.full")
                            .imageScale(.small)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        Text(verbatim: contextTitle)
                            .font(StudAppFont.footnote)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .lineLimit(self.isAccessibilitySize ? nil : 1)
                    }
                }
            }
        } trailing: {
            if !self.fileRef.isDownloadable {
                Image(systemName: "lock.fill")
                    .imageScale(.small)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "arrow.down.circle")
                    .studAppSymbolFont(size: 18, weight: .regular, relativeTo: .body)
                    .foregroundStyle(StudAppColor.brand)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: HitTarget.minimum)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.a11yLabel))
        .accessibilityValue(Text(verbatim: self.formattedSize(self.fileRef.filesize)))
        .accessibilityHint(self.fileRef.isDownloadable
            ? Text("feat.files.file.a11y_hint")
            : Text("feat.files.file.locked.a11y_hint"))
        .accessibilityAddTraits(self.fileRef.isDownloadable ? .isButton : [])
    }

    private var a11yLabel: String {
        if let contextTitle, contextTitle.isEmpty == false {
            return "\(self.fileRef.name), \(contextTitle)"
        }
        return self.fileRef.name
    }

    /// Date stamp for the row + matching action variant. The action
    /// only steers the `< 1 min` bucket verb ("just opened" vs
    /// "just uploaded"); from 1 min onwards the displays do not
    /// differ.
    private var subtitleStamp: (date: Date, action: RelativeTimeAction)? {
        switch self.section {
        case .opened:
            guard let opened = fileRef.lastOpenedAt else { return nil }
            return (opened, .opened)
        case .provided:
            return (self.fileRef.mkdate, .uploaded)
        case .uploadedByMe:
            return (self.fileRef.mkdate, .uploaded)
        case .personal:
            return (self.fileRef.mkdate, .uploaded)
        }
    }

    // File-type icons come from `StudAppFileTypeIcon` in StudIpUI
    // (see body above).

    private func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Previews

#Preview("Overview – Loaded") {
    let now = Date()
    let earlier = now.addingTimeInterval(-3_600)
    let yesterday = now.addingTimeInterval(-86_400)
    let opened: [FileRef] = [
        FileRef(
            id: "f-1",
            orgId: "nord",
            folderId: "fo-1",
            name: "Vorlesung-04.pdf",
            filesize: 1_234_567,
            mimeType: "application/pdf",
            isDownloadable: true,
            lastOpenedAt: now,
            mkdate: yesterday,
            chdate: yesterday
        ),
        FileRef(
            id: "f-2",
            orgId: "nord",
            folderId: "fo-1",
            name: "Foto-Aufgabe.jpg",
            filesize: 2_222_222,
            mimeType: "image/jpeg",
            isDownloadable: true,
            lastOpenedAt: earlier,
            mkdate: yesterday,
            chdate: yesterday
        )
    ]
    let provided: [FileRef] = [
        FileRef(
            id: "f-3",
            orgId: "nord",
            folderId: "fo-2",
            name: "Übungsblatt-12.pdf",
            filesize: 333_333,
            mimeType: "application/pdf",
            isDownloadable: true,
            mkdate: now,
            chdate: now
        )
    ]
    let vm = RecentFilesOverviewViewModel(
        initialState: RecentFilesOverviewState(
            opened: opened,
            provided: provided,
            uploadedByMe: [],
            currentUserId: "user-1"
        )
    )
    return NavigationStack {
        RecentFilesOverviewView(
            viewModel: vm,
            onSelectFile: { _ in },
            onSelectSection: { _ in }
        )
    }
}

#Preview("Overview – Empty") {
    let vm = RecentFilesOverviewViewModel(
        initialState: RecentFilesOverviewState(currentUserId: "user-1")
    )
    return NavigationStack {
        RecentFilesOverviewView(
            viewModel: vm,
            onSelectFile: { _ in },
            onSelectSection: { _ in }
        )
    }
}
